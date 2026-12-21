#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
# JSContext accepts classic scripts. Keep upstream files pristine, remove only ES
# module declarations and bound whitespace expansion in \hspace and \vskip.
{
    sed -e 's/^export //' -e 's/i<parseInt(num)/i<Math.min(128,parseInt(num))/' Vendor/MatTalX/core.js
    printf '\n'
    sed -e '/^import .* from "\.\/core.js";/d' -e 's/^export //' Vendor/MatTalX/completion.js
    printf '\n'
    cat Sources/Adapter.js
} > "$1"
