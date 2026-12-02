#!/usr/bin/env bash
# gather.sh <ecosystem> <package[@version]>   ecosystem: npm | pypi | brew | github
# Prints a JSON fact sheet. Read-only: nothing is installed or executed from the package.
set -uo pipefail
eco="${1:-}"; spec="${2:-}"
[ -z "$eco" ] || [ -z "$spec" ] && { echo '{"error":"usage: gather.sh <npm|pypi|brew|github> <package[@version]>"}'; exit 1; }
UA="-A install-security-review/1.0"
now=$(date -u +%s)

osv() { # osv <ecosystem> <name> [version]
  local body
  if [ -n "${3:-}" ]; then body=$(jq -nc --arg e "$1" --arg n "$2" --arg v "$3" '{version:$v,package:{name:$n,ecosystem:$e}}')
  else body=$(jq -nc --arg e "$1" --arg n "$2" '{package:{name:$n,ecosystem:$e}}'); fi
  curl -s $UA -m 20 -X POST https://api.osv.dev/v1/query -d "$body" \
   | jq -c '[.vulns[]? | {id, summary:(.summary//""|.[0:120]), severity:([.severity[]?.score]|first//""), aliases:(.aliases//[])}]' 2>/dev/null || echo '[]'
}

gh_repo() { # gh_repo <owner/repo>
  [ -z "$1" ] && { echo 'null'; return; }
  local j; j=$(curl -s $UA -m 20 "https://api.github.com/repos/$1" 2>/dev/null)
  echo "$j" | jq -c '{full_name, stars:.stargazers_count, forks:.forks_count, open_issues:.open_issues_count, archived, pushed_at, created_at, license:(.license.spdx_id//null), default_branch}' 2>/dev/null || echo 'null'
}

repo_slug() { echo "$1" | sed -E 's#^(git\+)?(https?://|git://|ssh://git@|git@)?(www\.)?github\.com[:/]##; s#\.git$##; s#/$##; s#^([^/]+/[^/]+).*#\1#' ; }

case "$eco" in
npm)
  if [[ "$spec" == @* ]]; then rest="${spec#@}"; else rest="$spec"; fi
  if [[ "$rest" == *@* ]]; then name="${rest%@*}"; ver="${rest##*@}"; else name="$rest"; ver=""; fi
  [[ "$spec" == @* ]] && name="@$name"
  meta=$(curl -s $UA -m 30 "https://registry.npmjs.org/$(printf %s "$name" | sed 's#/#%2F#')")
  [ "$(echo "$meta" | jq -r '.error//empty')" != "" ] && { echo "$meta" | jq -c '{error}'; exit 0; }
  latest=$(echo "$meta" | jq -r '.["dist-tags"].latest')
  [ -z "$ver" ] && ver="$latest"
  vj=$(echo "$meta" | jq -c --arg v "$ver" '.versions[$v] // .versions[.["dist-tags"].latest]')
  resolved=$(echo "$vj" | jq -r .version)
  dl=$(curl -s $UA -m 20 "https://api.npmjs.org/downloads/point/last-week/$name" | jq -r '.downloads//0')
  repo=$(echo "$vj" | jq -r '.repository.url // .repository // ""')
  slug=$(repo_slug "$repo")
  case "$slug" in */*) ghj=$(gh_repo "$slug");; *) ghj=null;; esac
  vulns=$(osv npm "$name" "$resolved")
  echo "$meta" | jq -c \
    --arg v "$resolved" --argjson vj "$vj" --argjson dl "$dl" --argjson gh "$ghj" --argjson vulns "$vulns" --argjson now "$now" '
    def age(t): if t then (($now - (t|sub("\\.[0-9]+Z$";"Z")|fromdateiso8601)) / 86400 | floor) else null end;
    {
      ecosystem:"npm", name:.name, requested:$v, latest:.["dist-tags"].latest,
      description:(.description//""|.[0:160]),
      license:($vj.license // .license // null),
      deprecated:($vj.deprecated // null),
      first_published:.time.created, first_published_days_ago:age(.time.created),
      version_published:.time[$v], version_published_days_ago:age(.time[$v]),
      last_publish:.time.modified, last_publish_days_ago:age(.time.modified),
      version_count:(.versions|length),
      weekly_downloads:$dl,
      maintainers:[.maintainers[]?.name], maintainer_count:(.maintainers|length),
      publisher:($vj._npmUser.name // null),
      install_scripts:($vj.scripts // {} | with_entries(select(.key|test("^(pre|post)?(install|prepare|uninstall)$")))),
      dependencies:($vj.dependencies//{}|keys), dependency_count:($vj.dependencies//{}|length),
      optional_dependency_count:($vj.optionalDependencies//{}|length),
      has_bin:($vj.bin != null), bin:($vj.bin//null),
      types:($vj.types // $vj.typings // null),
      unpacked_size:($vj.dist.unpackedSize//null), file_count:($vj.dist.fileCount//null),
      provenance:($vj.dist.attestations // null | if . then "attested" else "none" end),
      repository:(.repository.url // .repository // null), homepage:(.homepage//null),
      github:$gh,
      osv_vulns:$vulns, osv_vuln_count:($vulns|length)
    }'
  ;;
pypi)
  name="${spec%%==*}"; ver=""; [ "$spec" != "$name" ] && ver="${spec##*==}"
  url="https://pypi.org/pypi/$name/json"; [ -n "$ver" ] && url="https://pypi.org/pypi/$name/$ver/json"
  meta=$(curl -s $UA -m 30 "$url")
  [ "$(echo "$meta" | jq -r '.message//empty')" != "" ] && { echo "$meta" | jq -c '{error:.message}'; exit 0; }
  resolved=$(echo "$meta" | jq -r .info.version)
  full=$(curl -s $UA -m 30 "https://pypi.org/pypi/$name/json")
  proj=$(echo "$meta" | jq -r '[.info.project_urls // {} | to_entries[] | .value] + [.info.home_page//""] | map(select(test("github.com")))[0] // ""')
  slug=$(repo_slug "$proj"); case "$slug" in */*) ghj=$(gh_repo "$slug");; *) ghj=null;; esac
  vulns=$(osv PyPI "$name" "$resolved")
  dl=$(curl -s $UA -m 20 "https://pypistats.org/api/packages/$(echo "$name"|tr 'A-Z_' 'a-z-')/recent" | jq -r '.data.last_week//0' 2>/dev/null); [[ "$dl" =~ ^[0-9]+$ ]] || dl=null
  echo "$full" | jq -c --argjson m "$meta" --argjson gh "$ghj" --argjson vulns "$vulns" --argjson dl "$dl" --argjson now "$now" '
    def age(t): if t then (($now - (t|sub("\\.[0-9]+$";"")|. + "Z"|fromdateiso8601)) / 86400 | floor) else null end;
    ($m.info.version) as $v |
    (.releases | to_entries | map(select(.value|length>0)) | sort_by(.value[0].upload_time)) as $rel |
    {
      ecosystem:"pypi", name:$m.info.name, requested:$v, latest:.info.version,
      description:($m.info.summary//""|.[0:160]),
      license:($m.info.license // ([$m.info.classifiers[]?|select(startswith("License ::"))]|first) // null),
      yanked:($m.urls[0].yanked // false),
      first_published:($rel[0].value[0].upload_time), first_published_days_ago:age($rel[0].value[0].upload_time),
      version_published:($m.urls[0].upload_time), version_published_days_ago:age($m.urls[0].upload_time),
      last_publish:($rel[-1].value[0].upload_time), last_publish_days_ago:age($rel[-1].value[0].upload_time),
      version_count:($rel|length),
      weekly_downloads:$dl,
      author:($m.info.author // $m.info.author_email // null), maintainer:($m.info.maintainer//null),
      requires_python:($m.info.requires_python//null),
      dependencies:($m.info.requires_dist//[]|map(split(" ")[0]|split(";")[0])), dependency_count:($m.info.requires_dist//[]|length),
      has_sdist_only:([$m.urls[]?.packagetype]|index("bdist_wheel")==null),
      repository:$gh.full_name, homepage:($m.info.home_page//null),
      github:$gh,
      osv_vulns:$vulns, osv_vuln_count:($vulns|length)
    }'
  ;;
brew)
  meta=$(curl -s $UA -m 30 "https://formulae.brew.sh/api/formula/$spec.json")
  kind=formula
  if [ "$(echo "$meta" | jq -r 'type' 2>/dev/null)" != "object" ]; then meta=$(curl -s $UA -m 30 "https://formulae.brew.sh/api/cask/$spec.json"); kind=cask; fi
  [ "$(echo "$meta" | jq -r 'type' 2>/dev/null)" != "object" ] && { echo '{"error":"not found in homebrew-core or homebrew-cask; a third-party tap needs manual review"}'; exit 0; }
  if [ "$kind" = formula ]; then
    slug=$(repo_slug "$(echo "$meta" | jq -r '.homepage//""')"); case "$slug" in */*) ghj=$(gh_repo "$slug");; *) ghj=null;; esac
    echo "$meta" | jq -c --argjson gh "$ghj" '{ecosystem:"brew", kind:"formula", name, version:.versions.stable, description:(.desc//""), license, homepage, tap, deprecated, disabled, deprecation_reason, dependencies, dependency_count:(.dependencies|length), installs_30d:(.analytics.install["30d"][.name]//null), bottle:(.bottle.stable!=null), github:$gh}'
  else
    slug=$(repo_slug "$(echo "$meta" | jq -r '.homepage//""')"); case "$slug" in */*) ghj=$(gh_repo "$slug");; *) ghj=null;; esac
    echo "$meta" | jq -c --argjson gh "$ghj" '{ecosystem:"brew", kind:"cask", name:.token, version, description:(.desc//""), homepage, url, tap, deprecated, disabled, sha256, artifacts_kinds:[.artifacts[]?|keys[0]], installs_30d:(.analytics.install["30d"][.token]//null), github:$gh}'
  fi
  ;;
github)
  slug=$(repo_slug "$spec")
  ghj=$(gh_repo "$slug")
  # top-level file listing helps spot install scripts / binaries
  files=$(curl -s $UA -m 20 "https://api.github.com/repos/$slug/contents" | jq -c '[.[]?|.name]' 2>/dev/null || echo '[]')
  contribs=$(curl -s $UA -m 20 "https://api.github.com/repos/$slug/contributors?per_page=5" | jq -c '[.[]?|{login,contributions}]' 2>/dev/null || echo '[]')
  jq -nc --argjson gh "$ghj" --argjson files "$files" --argjson c "$contribs" '{ecosystem:"github", name:$gh.full_name, github:$gh, top_level_files:$files, top_contributors:$c}'
  ;;
*) echo '{"error":"unknown ecosystem"}';;
esac
