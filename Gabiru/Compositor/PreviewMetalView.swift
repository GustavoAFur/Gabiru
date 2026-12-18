import CoreImage
import CoreVideo
import MetalKit
import SwiftUI

struct PreviewMetalView: NSViewRepresentable {
    let store: PreviewStore

    func makeCoordinator() -> Coordinator {
        Coordinator(store: store)
    }

    func makeNSView(context: Context) -> MTKView {
        let view = MTKView(frame: .zero, device: context.coordinator.device)
        view.delegate = context.coordinator
        view.colorPixelFormat = .bgra8Unorm
        view.framebufferOnly = true
        view.isPaused = false
        view.enableSetNeedsDisplay = false
        view.preferredFramesPerSecond = 30
        view.clearColor = MTLClearColor(red: 0, green: 0, blue: 0, alpha: 1)
        view.autoResizeDrawable = true
        return view
    }

    func updateNSView(_ nsView: MTKView, context: Context) {
        context.coordinator.store = store
    }

    final class Coordinator: NSObject, MTKViewDelegate {
        var store: PreviewStore
        let device: MTLDevice?
        private let queue: MTLCommandQueue?
        private let pipeline: MTLRenderPipelineState?
        private var textureCache: CVMetalTextureCache?

        init(store: PreviewStore) {
            self.store = store
            let device = MTLCreateSystemDefaultDevice()
            self.device = device
            self.queue = device?.makeCommandQueue()
            self.pipeline = Self.makePipeline(device: device)
            if let device {
                CVMetalTextureCacheCreate(kCFAllocatorDefault, nil, device, nil, &textureCache)
            }
            super.init()
        }

        func mtkView(_ view: MTKView, drawableSizeWillChange size: CGSize) {}

        func draw(in view: MTKView) {
            guard let drawable = view.currentDrawable,
                  let descriptor = view.currentRenderPassDescriptor,
                  let queue,
                  let commandBuffer = queue.makeCommandBuffer() else {
                return
            }

            if let pipeline,
               let pixelBuffer = store.latestBuffer(),
               let cvTexture = makeCVTexture(from: pixelBuffer),
               let texture = CVMetalTextureGetTexture(cvTexture),
               let encoder = commandBuffer.makeRenderCommandEncoder(descriptor: descriptor) {
                encoder.setRenderPipelineState(pipeline)
                encoder.setFragmentTexture(texture, index: 0)
                encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
                encoder.endEncoding()
                commandBuffer.addCompletedHandler { _ in
                    _ = cvTexture
                }
            } else if let encoder = commandBuffer.makeRenderCommandEncoder(descriptor: descriptor) {
                encoder.endEncoding()
            } else {
                return
            }

            commandBuffer.present(drawable)
            commandBuffer.commit()
        }

        private func makeCVTexture(from pixelBuffer: CVPixelBuffer) -> CVMetalTexture? {
            guard let textureCache else { return nil }
            let width = CVPixelBufferGetWidth(pixelBuffer)
            let height = CVPixelBufferGetHeight(pixelBuffer)
            var cvTexture: CVMetalTexture?
            let status = CVMetalTextureCacheCreateTextureFromImage(
                kCFAllocatorDefault,
                textureCache,
                pixelBuffer,
                nil,
                .bgra8Unorm,
                width,
                height,
                0,
                &cvTexture
            )
            guard status == kCVReturnSuccess else { return nil }
            return cvTexture
        }

        private static func makePipeline(device: MTLDevice?) -> MTLRenderPipelineState? {
            guard let device else { return nil }
            let source = """
            #include <metal_stdlib>
            using namespace metal;

            struct VertexOut {
                float4 position [[position]];
                float2 uv;
            };

            vertex VertexOut previewVertex(uint vertexID [[vertex_id]]) {
                float2 p = float2((vertexID << 1) & 2, vertexID & 2);
                VertexOut out;
                out.position = float4(p * 2.0 - 1.0, 0.0, 1.0);
                out.uv = float2(p.x, 1.0 - p.y);
                return out;
            }

            fragment float4 previewFragment(VertexOut in [[stage_in]], texture2d<float> image [[texture(0)]]) {
                constexpr sampler linearSampler(filter::linear);
                return image.sample(linearSampler, in.uv);
            }
            """
            guard let library = try? device.makeLibrary(source: source, options: nil),
                  let vertexFunction = library.makeFunction(name: "previewVertex"),
                  let fragmentFunction = library.makeFunction(name: "previewFragment") else {
                return nil
            }
            let descriptor = MTLRenderPipelineDescriptor()
            descriptor.vertexFunction = vertexFunction
            descriptor.fragmentFunction = fragmentFunction
            descriptor.colorAttachments[0].pixelFormat = .bgra8Unorm
            return try? device.makeRenderPipelineState(descriptor: descriptor)
        }
    }
}
