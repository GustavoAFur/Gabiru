#!/bin/zsh
set -e
cd "$(dirname "$0")"

usage() {
    echo "Uso: ./bump-version.sh patch|minor|major"
    echo "     ./bump-version.sh set X.Y.Z"
    exit 1
}

current=$(sed -nE 's/^[[:space:]]*CFBundleShortVersionString: "([^"]+)".*/\1/p' project.yml | head -1)
if [[ ! "$current" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]]; then
    echo "Versão atual não segue SemVer (X.Y.Z): $current" >&2
    exit 1
fi

IFS=. read -r major minor patch <<< "$current"

case "$1" in
    patch)
        patch=$((patch + 1))
        ;;
    minor)
        minor=$((minor + 1))
        patch=0
        ;;
    major)
        major=$((major + 1))
        minor=0
        patch=0
        ;;
    set)
        if [[ $# -ne 2 || ! "$2" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]]; then
            usage
        fi
        IFS=. read -r major minor patch <<< "$2"
        ;;
    *)
        usage
        ;;
esac

new="$major.$minor.$patch"

NEW_VERSION="$new" perl -pi -e 's/^([ \t]*CFBundleShortVersionString:[ \t]*")[^"]*(")/${1}$ENV{NEW_VERSION}${2}/; s/^([ \t]*MARKETING_VERSION:[ \t]*")[^"]*(")/${1}$ENV{NEW_VERSION}${2}/' project.yml

echo "$current -> $new"
