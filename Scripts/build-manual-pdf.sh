#!/bin/zsh
# Builds the PDFs of the user manual from the Markdown in docs/manual:
# pandoc makes a standalone HTML page (pictures embedded, docs/manual/manual.css
# for the style), and a Chromium browser in headless mode prints it to A4.
#
#   Scripts/build-manual-pdf.sh          both languages
#   Scripts/build-manual-pdf.sh it       only the Italian manual
#
# Needs pandoc (brew install pandoc) and Google Chrome, Chromium or Microsoft Edge.
set -euo pipefail

root=${0:A:h:h}
manual=$root/docs/manual

typeset -A sources
sources=(en Bifora-Manual-en it Bifora-Manuale-it)
typeset -A contents
contents=(en "Contents" it "Indice")

browser=""
for candidate in \
  "/Applications/Google Chrome.app/Contents/MacOS/Google Chrome" \
  "/Applications/Chromium.app/Contents/MacOS/Chromium" \
  "/Applications/Microsoft Edge.app/Contents/MacOS/Microsoft Edge"; do
  if [[ -x $candidate ]]; then browser=$candidate; break; fi
done
[[ -n $browser ]] || { print -u2 "No Chrome, Chromium or Edge found in /Applications."; exit 1; }
command -v pandoc >/dev/null || { print -u2 "pandoc is missing: brew install pandoc"; exit 1; }

work=$(mktemp -d)
trap 'rm -rf $work' EXIT

languages=(en it)
(( $# )) && languages=($@)
for lang in $languages; do
  name=${sources[$lang]:?unknown language $lang}
  # Line 1 is the title, line 3 the date in italics: they go to the title
  # page, above the table of contents, and the rest is the body.
  title=$(sed -n '1s/^# //p' $manual/$name.md)
  date=$(sed -n '3s/^\*\(.*\)\*$/\1/p' $manual/$name.md)
  tail -n +4 $manual/$name.md | pandoc \
    --from gfm --to html5 --standalone --embed-resources \
    --resource-path $manual --css $manual/manual.css \
    --toc --toc-depth 2 --metadata toc-title="${contents[$lang]}" \
    --metadata title="$title" --metadata date="$date" --metadata lang=$lang \
    --output $work/$name.html
  "$browser" --headless=new --disable-gpu --no-pdf-header-footer \
    --user-data-dir=$work/profile \
    --print-to-pdf=$manual/$name.pdf "file://$work/$name.html" 2>/dev/null
  print "Created docs/manual/$name.pdf"
done
