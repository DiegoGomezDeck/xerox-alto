#!/bin/bash

set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
SANDBOX="$(mktemp -d)"
FAILURES=0
SERVER=""

trap '[ -z "${SERVER}" ] || kill "${SERVER}"; rm -rf "${SANDBOX}"' EXIT

assertEquals() {
   if [ "$2" == "$1" ]; then
      echo "ok: $3"
   else
      printf 'FAILED: %s\n   expected: %s\n   actual:   %s\n' "$3" "$1" "$2"
      FAILURES=$((FAILURES + 1))
   fi
}

write() {
   mkdir -p "$(dirname "$1")"
   printf '%s' "$2" > "$1"
}

list() {
   (cd "${ORIGIN}" && find . -type f ! -name files.sha256 | sed 's|^\./||' | LC_ALL=C sort | xargs sha256sum) > "${SANDBOX}/list"
   mv "${SANDBOX}/list" "${ORIGIN}/files.sha256"
}

makeOrigin() {
   rm -rf "${ORIGIN}" "${SITE}"
   write "${ORIGIN}/index.html" '<html data-public lang="en">lobby'
   write "${ORIGIN}/room.html" '<html data-public lang="en">room'
   write "${ORIGIN}/entrance.html" '<div>notice'
   write "${ORIGIN}/help/games.html" '<p>games'
   write "${ORIGIN}/restricted/disks/games.dsk" games
   write "${ORIGIN}/unlisted.txt" unlisted
   list
   sed -i '/unlisted/d' "${ORIGIN}/files.sha256"
}

serve() {
   python3 -u -m http.server --bind 127.0.0.1 --directory "${SANDBOX}" 0 > "${SANDBOX}/port" 2> "${SANDBOX}/requests" &
   SERVER=$!
   until grep -q 'port [0-9]' "${SANDBOX}/port"; do sleep 0.1; done
   ADDRESS="http://127.0.0.1:$(sed -E 's/.*port ([0-9]+).*/\1/' "${SANDBOX}/port")/origin"
}

fetchSite() {
   SITE_ORIGIN="$1" "${ROOT}/fetch-site.sh" "${SITE}" > "${SANDBOX}/output" 2>&1 && echo fetched || tail -1 "${SANDBOX}/output"
}

ORIGIN="${SANDBOX}/origin"
SITE="${SANDBOX}/site"
mkdir -p "${ORIGIN}"
serve

makeOrigin
assertEquals "fetched" "$(fetchSite "${ADDRESS}/")" "fetch-site copies a site whole"
assertEquals "entrance.html
help/games.html
index.html
restricted/disks/games.dsk
room.html" "$(cd "${SITE}" 2> /dev/null && find . -type f | sed 's|^\./||' | LC_ALL=C sort)" "fetch-site copies the files that the site lists, and not the list"
assertEquals "" "$(grep -F 127.0.0.1 "${SANDBOX}/output" || true)" "fetch-site does not say where the site comes from"

makeOrigin
write "${ORIGIN}/room.html" '<html data-public lang="en">other'
assertEquals "fetch-site: a file is not the one listed" "$(fetchSite "${ADDRESS}")" "fetch-site fails when a file is not the one listed"

makeOrigin
rm "${ORIGIN}/restricted/disks/games.dsk"
assertEquals "fetch-site: cannot fetch every file" "$(fetchSite "${ADDRESS}")" "fetch-site fails when a file is missing"
assertEquals "" "$(grep -F 127.0.0.1 "${SANDBOX}/output" || true)" "fetch-site does not say it when it fails either"

makeOrigin
rm "${ORIGIN}/files.sha256"
assertEquals "fetch-site: cannot fetch the list of files" "$(fetchSite "${ADDRESS}")" "fetch-site fails when the site has no list"

makeOrigin
write "${ORIGIN}/museum.html" '<html lang="en">museum'
list
assertEquals "fetch-site: museum.html does not ask the visitor to enter first" "$(fetchSite "${ADDRESS}")" "fetch-site fails when a page does not ask the visitor to enter first"

makeOrigin
write "${ORIGIN}/help/games.html" "<a href=\"${ADDRESS}/\">games</a>"
list
assertEquals "fetch-site: a file names the place the site comes from" "$(fetchSite "${ADDRESS}")" "fetch-site fails when a file names the place it comes from"

for path in ../outside.txt /tmp/outside.txt 'help/a"b.html'; do
   makeOrigin
   printf '%064d  %s\n' 0 "${path}" >> "${ORIGIN}/files.sha256"
   assertEquals "fetch-site: the list has a path that is not expected" "$(fetchSite "${ADDRESS}")" "fetch-site refuses the path ${path}"
done

assertEquals "fetch-site: SITE_ORIGIN does not say where the site is" "$(fetchSite "")" "fetch-site fails when nobody said where the site is"

[ "${FAILURES}" -eq 0 ]
