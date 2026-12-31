#!/bin/bash
# Usage: SITE_ORIGIN=<address of the site> ./fetch-site.sh <new folder>

set -euo pipefail

site="$1"
origin="${SITE_ORIGIN%/}"
list="$(mktemp)"
requests="$(mktemp)"
trap 'rm -f "${list}" "${requests}"' EXIT

fail() {
   echo "fetch-site: $1" >&2
   exit 1
}

fetchList() {
   curl --fail --silent --location --retry 3 --max-time 60 --output "${list}" "${origin}/files.sha256" || fail "cannot fetch the list of files"
   [ -s "${list}" ] || fail "the list of files is empty"
}

checkPaths() {
   if grep -qvE '^[0-9a-f]{64}  [A-Za-z0-9_][A-Za-z0-9._/-]*$' "${list}" || grep -qF '..' "${list}"; then
      fail "the list has a path that is not expected"
   fi
}

fetchFiles() {
   cut -c67- "${list}" | while IFS= read -r path; do
      printf 'url = "%s/%s"\noutput = "%s/%s"\n' "${origin}" "${path}" "${site}" "${path}"
   done > "${requests}"
   curl --fail --silent --location --retry 3 --create-dirs --parallel --parallel-max 8 --config "${requests}" || fail "cannot fetch every file"
}

checkFiles() {
   (cd "${site}" && sha256sum --check --strict --quiet "${list}") || fail "a file is not the one listed"
}

checkPagesAskFirst() {
   local page
   for page in "${site}"/*.html; do
      if grep -q '<html' "${page}" && ! grep -q '<html data-public ' "${page}"; then
         fail "$(basename "${page}") does not ask the visitor to enter first"
      fi
   done
}

checkOriginIsNotNamed() {
   local host="${origin#*://}"
   if grep -rqF -e "${host%%/*}" "${site}"; then
      fail "a file names the place the site comes from"
   fi
}

[ -n "${origin}" ] || fail "SITE_ORIGIN does not say where the site is"
fetchList
checkPaths
fetchFiles
checkFiles
checkPagesAskFirst
checkOriginIsNotNamed
echo "$(wc -l < "${list}") files, $(du -sm "${site}" | cut -f1) MB"
