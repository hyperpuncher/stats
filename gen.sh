#!/usr/bin/env bash
#
# gen.sh - render a GitHub stats card (and optional pinned repo rows) as SVG.
#
# one GraphQL call. requirements: bash, gh, jq (all three ship on github runners).
# usage: ./gen.sh [username] [output.svg]
#
# writes self-theming SVGs using prefers-color-scheme.
set -euo pipefail

# ------------------------------------------------------------------ config
USER_NAME="${1:-$(gh api user --jq .login)}"
OUT_FILE="${2:-profile/card.svg}"

# only owned, non-fork repos are counted, so the star total and the language
# total are governed by the same repo set.
# override from the environment or your workflow:
#   LANGS_COUNT=12 EXCLUDE_REPOS="repo-a repo-b" PINS="pi-ui leantube" ./gen.sh
LANGS_COUNT="${LANGS_COUNT:-16}"
EXCLUDE_REPOS="${EXCLUDE_REPOS:-}"
PINS="${PINS:-}"
PINS_DIR="${PINS_DIR:-profile/pins}"
WIDTH="${WIDTH:-712}"
BORDER="${BORDER:-auto}" # auto (borderless when bg=none), true, or false
README_FILE="${README_FILE:-}"
BRANCH="${BRANCH:-card}"
REPO_SLUG="${REPO_SLUG:-$USER_NAME/$USER_NAME}"

# palette catalog: name:bg:title:text:icon[:desc:muted:star:line]
# bg=none renders transparent. optional fields default to text/text/icon/title.
# existing named palettes match github-stats-extended (MIT).
CATALOG=(
	"iris_light:none:6e4fa3:1f2328:7c5cbf:3d444d:656d76:b87a14:d0d7de"
	"iris_dark:none:c4a7e7:f0f6fc:a78bca:c9d1d9:8b949e:f6c177:30363d"
	"primer_light:none:1f2328:1f2328:59636e:3d444d:656d76:bf8700:d0d7de"
	"primer_dark:none:f0f6fc:f0f6fc:9198a1:c9d1d9:8b949e:e3b341:30363d"
	"aura:15141b:a277ff:61ffca:ffca85"
	"catppuccin_latte:eff1f5:137980:4c4f69:8839ef"
	"catppuccin_mocha:1e1e2e:94e2d5:cdd6f4:cba6f7"
	"tokyonight:1a1b27:70a5fd:38bdae:bf91f3"
	"dracula:282a36:ff6e96:f8f8f2:79dafa"
	"radical:141321:fe428e:a9fef7:f8d847"
	"gruvbox:282828:fabd2f:8ec07c:fe8019"
	"onedark:282c34:e4bf7a:df6d74:8eb573"
	"github_dark:0d1117:58a6ff:c3d1d9:1f6feb"
	"nord:2e3440:81a1c1:d8dee9:88c0d0"
	"synthwave:2b213a:e2e9ec:e5289e:ef8539"
	"cobalt:193549:e683d9:75eeb2:0480ef"
	"monokai:272822:eb1f6a:f1f1eb:e28905"
	"ocean_dark:151a28:8957b2:92d534:ffffff"
	"rose_pine:191724:9ccfd8:e0def4:ebbcba"
	"rose_pine_moon:232136:9ccfd8:e0def4:ea9a97"
	"rose_pine_dawn:faf4ed:56949f:575279:d7827e"
)
THEME_NAMES=""
for entry in "${CATALOG[@]}"; do THEME_NAMES+="${entry%%:*} "; done

# light palette first, then dark. one name uses that palette in both schemes.
THEME="${THEME:-iris_light iris_dark}"

# sets P_BG P_TITLE P_TEXT P_ICON P_DESC P_MUTED P_STAR P_LINE P_SUB_OP
palette_of() {
	local entry
	for entry in "${CATALOG[@]}"; do
		case "$entry" in
		"$1:"*)
			IFS=: read -r _ P_BG P_TITLE P_TEXT P_ICON P_DESC P_MUTED P_STAR P_LINE <<<"$entry"
			P_SUB_OP="${P_MUTED:+1}"
			P_SUB_OP="${P_SUB_OP:-0.55}"
			P_DESC="${P_DESC:-$P_TEXT}"
			P_MUTED="${P_MUTED:-$P_TEXT}"
			P_STAR="${P_STAR:-$P_ICON}"
			P_LINE="${P_LINE:-$P_TITLE}"
			return 0
			;;
		esac
	done
	return 1
}

card_css_for() {
	local fill="none"
	[ "$P_BG" = "none" ] || fill="#$P_BG"
	cat <<EOF
    .bg { fill: $fill; stroke: #$P_TITLE; stroke-opacity: 0.3; }
    .header { font-size: 18px; font-weight: 600; fill: #$P_TITLE; }
    .sub { font-size: 12px; fill: #$P_MUTED; opacity: $P_SUB_OP; }
    .stat { font-size: 14px; font-weight: 600; fill: #$P_TEXT; }
    .lang { font-size: 13px; fill: #$P_TEXT; }
    .icon { fill: #$P_ICON; }
EOF
}

pin_css_for() {
	cat <<EOF
    .hdr { font-size: 12px; font-weight: 600; fill: #$P_MUTED; }
    .name { font-size: 13px; font-weight: 600; fill: #$P_TITLE; }
    .desc { font-size: 12.5px; fill: #$P_DESC; }
    .muted { font-size: 12.5px; fill: #$P_MUTED; }
    .stars { font-size: 12.5px; font-weight: 600; fill: #$P_TEXT; }
    .star-icon { fill: #$P_STAR; }
    .line { stroke: #$P_LINE; }
EOF
}

read -r light dark <<<"$THEME"
[ -n "$light" ] || {
	echo "THEME must name a palette" >&2
	exit 1
}
[ -n "$dark" ] || dark=$light

palette_of "$light" || {
	echo "unknown theme '$light'. available: $THEME_NAMES" >&2
	exit 1
}
light_bg=$P_BG
card_css=$(card_css_for)
pin_css=$(pin_css_for)

if [ "$dark" != "$light" ]; then
	palette_of "$dark" || {
		echo "unknown theme '$dark'. available: $THEME_NAMES" >&2
		exit 1
	}
	card_css+=$'
    @media (prefers-color-scheme: dark) {
'$(card_css_for)$'
    }'
	pin_css+=$'
    @media (prefers-color-scheme: dark) {
'$(pin_css_for)$'
    }'
fi

case "$BORDER" in
auto) [ "$light_bg" = "none" ] && SHOW_BORDER=0 || SHOW_BORDER=1 ;;
true | 1 | yes) SHOW_BORDER=1 ;;
false | 0 | no) SHOW_BORDER=0 ;;
*)
	echo "unknown BORDER '$BORDER' (expected auto, true, or false)" >&2
	exit 1
	;;
esac

# ------------------------------------------------------------------ layout
if [ "$SHOW_BORDER" -eq 1 ]; then
	PAD_X=25 PAD_BOT=25 HEADER_Y=45
else
	PAD_X=0 PAD_BOT=2 HEADER_Y=20
fi

STAT_X=$PAD_X
STAT_LABEL_X=25 # local to STAT_X; the 16px icon occupies 0..16
STAT_VALUE_GAP=12
STAT_Y=$((HEADER_Y + 37))
STAT_ROW=38
MAX_VALUE_W=52 # worst case value at 14px, roughly "1234.6k"
BAR_Y=$((HEADER_Y + 41))
LANG_Y=$((HEADER_Y + 67))
LANG_GUTTER=24
LANG_ROW=29
BAR_RADIUS=4

# label advance widths at 14px/600 in system-ui, in tenths of a pixel.
# measured in DejaVu (wider than SF Pro/Segoe UI) so other platforms get slack.
LABEL_W=(1225 965 629 809 799 1238 780)
max_label_w=$(printf '%s
' "${LABEL_W[@]}" | sort -n | tail -1)
STAT_VALUE_X=$((STAT_LABEL_X + (max_label_w + 9) / 10 + STAT_VALUE_GAP + MAX_VALUE_W))
COLUMN_GAP=$((WIDTH >= 680 ? 48 : 35))
LANG_X=$((STAT_X + STAT_VALUE_X + COLUMN_GAP))
BAR_X=$LANG_X
CARD_W=$WIDTH
BAR_W=$((CARD_W - LANG_X - PAD_X))
if [ "$BAR_W" -lt 260 ]; then
	BAR_W=260
	CARD_W=$((LANG_X + BAR_W + PAD_X))
fi
LANG_COL=$(((BAR_W + LANG_GUTTER) / 2))

# ------------------------------------------------------------------ fetch
# all-time commits and distinct contributed repos come from summing GitHub's
# contribution years in one call. 100 is GitHub's per-year ceiling.
MAX_CONTRIB_REPOS=100
year_blocks=""
for y in $(seq 2008 "$(date -u +%Y)"); do
	year_blocks+="  y$y: contributionsCollection(from: \"$y-01-01T00:00:00Z\", to: \"$y-12-31T23:59:59Z\") {
    totalCommitContributions restrictedContributionsCount
    commitContributionsByRepository(maxRepositories: $MAX_CONTRIB_REPOS) { repository { nameWithOwner } }
    issueContributionsByRepository(maxRepositories: $MAX_CONTRIB_REPOS) { repository { nameWithOwner } }
    pullRequestContributionsByRepository(maxRepositories: $MAX_CONTRIB_REPOS) { repository { nameWithOwner } }
    repositoryContributions(first: $MAX_CONTRIB_REPOS) { nodes { repository { nameWithOwner } } }
  }
"
done

# optional pinned repos are queried as root aliases in the same GraphQL call.
pin_blocks=""
read -r -a PIN_LIST <<<"$PINS"
for i in "${!PIN_LIST[@]}"; do
	tok="${PIN_LIST[$i]}"
	if [[ $tok == */* ]]; then
		p_owner="${tok%%/*}" p_name="${tok#*/}"
	else
		p_owner="$USER_NAME" p_name="$tok"
	fi
	pin_blocks+="  pin_$i: repository(owner: \"$p_owner\", name: \"$p_name\") {
    name description stargazerCount primaryLanguage { name color }
  }
"
done

# shellcheck disable=SC2016 # GraphQL variable, not a shell variable
Q_USER_HEAD='  user(login: $login) {
    login name createdAt
    prs: pullRequests(first: 1) { totalCount }
    merged: pullRequests(states: MERGED) { totalCount }
    openIssues: issues(states: OPEN) { totalCount }
    closedIssues: issues(states: CLOSED) { totalCount }
'
Q_TAIL='    calendar: contributionsCollection { contributionCalendar { weeks { contributionDays { date contributionCount } } } }
    repos: repositories(first: 100, ownerAffiliations: OWNER, isFork: false) {
      totalCount
      pageInfo { hasNextPage }
      nodes {
        name isPrivate stargazerCount
        languages(first: 10, orderBy: {field: SIZE, direction: DESC}) {
          edges { size node { name color } }
        }
      }
    }
  }
}'
# shellcheck disable=SC2016
query=$'query($login: String!) {
'"${pin_blocks}${Q_USER_HEAD}${year_blocks}${Q_TAIL}"

# retry on transient edge 502 html responses before giving up.
tries=0
until data=$(gh api graphql -f query="$query" -F login="$USER_NAME" 2>&1) && [[ $data == '{'* ]]; do
	tries=$((tries + 1))
	if [ "$tries" -ge 3 ]; then
		echo "github returned no usable json after $tries tries: ${data:0:300}" >&2
		exit 1
	fi
	sleep 5
done

# ------------------------------------------------------------------ parse
# bash 5.2+ expands & in parameter substitution replacements unless disabled
shopt -u patsub_replacement 2>/dev/null || true

xml_esc() {
	local s=$1
	s=${s//&/&amp;}
	s=${s//</&lt;}
	s=${s//>/&gt;}
	s=${s//\"/&quot;}
	printf '%s' "$s"
}

# under 1000 plain, otherwise one decimal and a k, rounded.
kfmt() {
	local n=$1
	if [ "$n" -lt 1000 ]; then
		printf '%s' "$n"
		return
	fi
	local tenths=$(((n + 50) / 100))
	printf '%s.%sk' $((tenths / 10)) $((tenths % 10))
}

{
	read -r name
	read -r since
	read -r stars
	read -r prs
	read -r merged
	read -r issues
	read -r busiest
	read -r busiest_date
	read -r commits
	read -r contribs
	read -r private
	read -r nextpage
} < <(jq -r --arg me "$USER_NAME/" '
  .data.user as $u
  | ($u.calendar.contributionCalendar.weeks | map(.contributionDays) | add) as $days
  | ($days | max_by(.contributionCount)) as $peak
  | [$u | to_entries[] | select(.key | test("^y[0-9]+$")) | .value] as $years
  | (
      ($u.name // $u.login),
      ($u.createdAt | split("-")[0]),
      ([$u.repos.nodes[].stargazerCount] | add // 0 | tostring),
      ($u.prs.totalCount | tostring),
      ($u.merged.totalCount | tostring),
      ($u.openIssues.totalCount + $u.closedIssues.totalCount | tostring),
      ($peak.contributionCount | tostring),
      $peak.date,
      ([$years[] | (.totalCommitContributions + .restrictedContributionsCount)] | add // 0 | tostring),
      ([$years[] | (
        .commitContributionsByRepository[]?.repository.nameWithOwner,
        .issueContributionsByRepository[]?.repository.nameWithOwner,
        .pullRequestContributionsByRepository[]?.repository.nameWithOwner,
        .repositoryContributions.nodes[]?.repository.nameWithOwner
      )] | map(select(. != null and (startswith($me) | not))) | unique | length | tostring),
      ([$u.repos.nodes[] | select(.isPrivate)] | length | tostring),
      ($u.repos.pageInfo.hasNextPage | tostring)
    )
' <<<"$data")

[ "$private" -gt 0 ] ||
	echo "::warning::no private repos visible. either you have none, or the token cannot read them, and then the language mix is public-only"
[ "$nextpage" = "true" ] &&
	echo "warning: more than 100 owned repos, only the first 100 are counted" >&2

langs=$(jq -r --arg skip "$EXCLUDE_REPOS" --argjson n "$LANGS_COUNT" --argjson barw "$BAR_W" '
  ($skip | split(" ") | map(select(length > 0))) as $skip
  | [ .data.user.repos.nodes[]
      | . as $r
      | select(($skip | index($r.name)) == null)
      | .languages.edges[] ]
  | group_by(.node.name)
  | map({name: .[0].node.name, color: (.[0].node.color // "8b949e" | ltrimstr("#")), size: (map(.size) | add)})
  | sort_by(-.size)
  | .[0:$n]
  | (map(.size) | add) as $total
  | reduce .[] as $l ({x: 0, rows: []};
      ($l.size * 100 / $total) as $p
      | {x: (.x + $p * $barw / 100),
         rows: (.rows + [{name: $l.name, color: $l.color, pct: $p,
                          x: .x, w: ($p * $barw / 100 + 0.6)}])})
  | .rows[]
  | "\(.x)\t\(.w)\t\(.pct)\t\(.color)\t\(.name)"
' <<<"$data")

n_langs=$(awk 'END { print NR }' <<<"$langs")
if [ "$n_langs" -eq 0 ]; then
	echo "no languages found for $USER_NAME" >&2
	exit 1
fi
ROWS_PER_COL=$(((n_langs + 1) / 2))

values=("$(kfmt "$stars")" "$(kfmt "$commits")" "$(kfmt "$prs")" "$(kfmt "$merged")"
	"$(kfmt "$issues")" "$(kfmt "$contribs")" "$(kfmt "$busiest")")
labels=("Total Stars Earned" "Total Commits" "Total PRs" "Merged PRs"
	"Total Issues" "Repos contributed" "Busiest day")
icons=("star" "commits" "prs" "prs_merged" "issues" "contribs" "flame")

STAT_BOTTOM=$((STAT_Y + (${#labels[@]} - 1) * STAT_ROW + 16))
LANG_BOTTOM=$((LANG_Y + (ROWS_PER_COL - 1) * LANG_ROW + 12))
CARD_H=$(((STAT_BOTTOM > LANG_BOTTOM ? STAT_BOTTOM : LANG_BOTTOM) + PAD_BOT))

STAR_PATH='M8 .25a.75.75 0 01.673.418l1.882 3.815 4.21.612a.75.75 0 01.416 1.279l-3.046 2.97.719 4.192a.75.75 0 01-1.088.791L8 12.347l-3.766 1.98a.75.75 0 01-1.088-.79l.72-4.194L.818 6.374a.75.75 0 01.416-1.28l4.21-.611L7.327.668A.75.75 0 018 .25zm0 2.445L6.615 5.5a.75.75 0 01-.564.41l-3.097.45 2.24 2.184a.75.75 0 01.216.664l-.528 3.084 2.769-1.456a.75.75 0 01.698 0l2.77 1.456-.53-3.084a.75.75 0 01.216-.664l2.24-2.183-3.096-.45a.75.75 0 01-.564-.41L8 2.694v.001z'

# ------------------------------------------------------------------ render card
mkdir -p "$(dirname "$OUT_FILE")"
name_svg=$(xml_esc "$name")

bar_rects=""
lang_rows=""
desc_langs=""
i=0
while IFS=$'\t' read -r bx bw pct color lname; do
	bar_rects+=$(printf '<rect x="%.1f" y="0" width="%.1f" height="8" fill="#%s"/>' "$bx" "$bw" "$color")
	col=$((i / ROWS_PER_COL))
	row=$((i % ROWS_PER_COL))
	x=$((LANG_X + col * LANG_COL))
	y=$((LANG_Y + row * LANG_ROW))
	pct_str=$(printf '%.1f%%' "$pct")
	lname_svg=$(xml_esc "$lname")
	lang_rows+=$(printf '<g transform="translate(%d, %d)"><circle cx="5" cy="6" r="5" fill="#%s"/><text class="lang" x="15" y="10">%s</text><text class="lang num" x="%d" y="10" text-anchor="end">%s</text></g>' \
		"$x" "$y" "$color" "$lname_svg" $((LANG_COL - LANG_GUTTER)) "$pct_str")
	desc_langs+=$(printf '%s %s, ' "$lname_svg" "$pct_str")
	i=$((i + 1))
done <<<"$langs"

stat_rows=""
desc_stats=""
for idx in "${!labels[@]}"; do
	y=$((STAT_Y + idx * STAT_ROW))
	stat_rows+=$(printf '<g transform="translate(%d, %d)"><use href="#i-%s" class="icon" width="16" height="16"/><text class="stat" x="%d" y="12.5">%s</text><text class="stat num" x="%d" y="12.5" text-anchor="end">%s</text></g>' \
		"$STAT_X" "$y" "${icons[$idx]}" "$STAT_LABEL_X" "${labels[$idx]}" "$STAT_VALUE_X" "${values[$idx]}")
	desc_stats+=$(printf '%s %s, ' "${labels[$idx]}" "${values[$idx]}")
done

bg_rect=""
[ "$SHOW_BORDER" -eq 1 ] &&
	bg_rect=$(printf '  <rect class="bg" x="0.5" y="0.5" width="%d" height="%d" rx="8"/>' $((CARD_W - 1)) $((CARD_H - 1)))

cat >"$OUT_FILE" <<EOF
<svg width="$CARD_W" height="$CARD_H" viewBox="0 0 $CARD_W $CARD_H" fill="none" xmlns="http://www.w3.org/2000/svg" role="img" aria-labelledby="titleId descId">
  <title id="titleId">$name_svg's GitHub Stats</title>
  <desc id="descId">$desc_stats on $busiest_date. Most used languages: $desc_langs</desc>
  <style>
    text { font-family: system-ui, sans-serif; }
    .num { font-variant-numeric: tabular-nums; font-feature-settings: "tnum" 1; }
$card_css
  </style>
  <defs>
    <clipPath id="bar-clip"><rect x="0" y="0" width="$BAR_W" height="8" rx="$BAR_RADIUS"/></clipPath>
    <symbol id="i-star" viewBox="0 0 16 16"><path fill-rule="evenodd" d="$STAR_PATH"/></symbol>
    <symbol id="i-commits" viewBox="0 0 16 16"><path fill-rule="evenodd" d="M1.643 3.143L.427 1.927A.25.25 0 000 2.104V5.75c0 .138.112.25.25.25h3.646a.25.25 0 00.177-.427L2.715 4.215a6.5 6.5 0 11-1.18 4.458.75.75 0 10-1.493.154 8.001 8.001 0 101.6-5.684zM7.75 4a.75.75 0 01.75.75v2.992l2.028.812a.75.75 0 01-.557 1.392l-2.5-1A.75.75 0 017 8.25v-3.5A.75.75 0 017.75 4z"/></symbol>
    <symbol id="i-prs" viewBox="0 0 16 16"><path fill-rule="evenodd" d="M7.177 3.073L9.573.677A.25.25 0 0110 .854v4.792a.25.25 0 01-.427.177L7.177 3.427a.25.25 0 010-.354zM3.75 2.5a.75.75 0 100 1.5.75.75 0 000-1.5zm-2.25.75a2.25 2.25 0 113 2.122v5.256a2.251 2.251 0 11-1.5 0V5.372A2.25 2.25 0 011.5 3.25zM11 2.5h-1V4h1a1 1 0 011 1v5.628a2.251 2.251 0 101.5 0V5A2.5 2.5 0 0011 2.5zm1 10.25a.75.75 0 111.5 0 .75.75 0 01-1.5 0zM3.75 12a.75.75 0 100 1.5.75.75 0 000-1.5z"/></symbol>
    <symbol id="i-prs_merged" viewBox="0 0 16 16"><path fill-rule="evenodd" d="M5.45 5.154A4.25 4.25 0 0 0 9.25 7.5h1.378a2.251 2.251 0 1 1 0 1.5H9.25A5.734 5.734 0 0 1 5 7.123v3.505a2.25 2.25 0 1 1-1.5 0V5.372a2.25 2.25 0 1 1 1.95-.218ZM4.25 13.5a.75.75 0 1 0 0-1.5.75.75 0 0 0 0 1.5Zm8.5-4.5a.75.75 0 1 0 0-1.5.75.75 0 0 0 0 1.5ZM5 3.25a.75.75 0 1 0 0 .005V3.25Z"/></symbol>
    <symbol id="i-issues" viewBox="0 0 16 16"><path fill-rule="evenodd" d="M8 1.5a6.5 6.5 0 100 13 6.5 6.5 0 000-13zM0 8a8 8 0 1116 0A8 8 0 010 8zm9 3a1 1 0 11-2 0 1 1 0 012 0zm-.25-6.25a.75.75 0 00-1.5 0v3.5a.75.75 0 001.5 0v-3.5z"/></symbol>
    <symbol id="i-contribs" viewBox="0 0 16 16"><path fill-rule="evenodd" d="M2 2.5A2.5 2.5 0 014.5 0h8.75a.75.75 0 01.75.75v12.5a.75.75 0 01-.75.75h-2.5a.75.75 0 110-1.5h1.75v-2h-8a1 1 0 00-.714 1.7.75.75 0 01-1.072 1.05A2.495 2.495 0 012 11.5v-9zm10.5-1V9h-8c-.356 0-.694.074-1 .208V2.5a1 1 0 011-1h8zM5 12.25v3.25a.25.25 0 00.4.2l1.45-1.087a.25.25 0 01.3 0L8.6 15.7a.25.25 0 00.4-.2v-3.25a.25.25 0 00-.25-.25h-3.5a.25.25 0 00-.25.25z"/></symbol>
    <symbol id="i-flame" viewBox="0 0 16 16"><path fill-rule="evenodd" d="M9.533.753V.752c.217 2.385 1.463 3.626 2.653 4.81C13.37 6.74 14.498 7.863 14.498 10c0 3.5-3 6-6.5 6S1.5 13.512 1.5 10c0-1.298.536-2.56 1.425-3.286.376-.308.862 0 1.035.454C4.46 8.487 5.581 8.419 6 8c.282-.282.341-.811-.003-1.5C4.34 3.187 7.035.75 8.77.146c.39-.137.726.194.763.607ZM7.998 14.5c2.832 0 5-1.98 5-4.5 0-1.463-.68-2.19-1.879-3.383l-.036-.037c-1.013-1.008-2.3-2.29-2.834-4.434-.322.256-.63.579-.864.953-.432.696-.621 1.58-.046 2.73.473.947.67 2.284-.278 3.232-.61.61-1.545.84-2.403.633a2.79 2.79 0 0 1-1.436-.874A3.198 3.198 0 0 0 3 10c0 2.53 2.164 4.5 4.998 4.5Z"/></symbol>
  </defs>
$bg_rect
  <text class="header" x="$PAD_X" y="$HEADER_Y">$name_svg's GitHub Stats</text>
  <text class="sub" x="$((CARD_W - PAD_X))" y="$HEADER_Y" text-anchor="end">since $since</text>
  <g transform="translate($BAR_X, $BAR_Y)"><g clip-path="url(#bar-clip)">$bar_rects</g></g>
  $stat_rows
  $lang_rows
</svg>
EOF

echo "wrote $OUT_FILE"

# ------------------------------------------------------------------ render pins
if [ "${#PIN_LIST[@]}" -gt 0 ]; then
	mkdir -p "$PINS_DIR"
	PIN_H=32
	PIN_DESC_X=112
	PIN_LANG_X=$((CARD_W - 166))
	PIN_STAR_X=$((CARD_W - 42))
	PIN_MAX_DESC=$(((PIN_LANG_X - PIN_DESC_X - 18) * 10 / 67))
	[ "$PIN_MAX_DESC" -lt 24 ] && PIN_MAX_DESC=24

	cat >"$PINS_DIR/header.svg" <<EOF
<svg width="$CARD_W" height="26" viewBox="0 0 $CARD_W 26" fill="none" xmlns="http://www.w3.org/2000/svg" role="img" aria-label="Pinned repositories header">
  <style>
    text { font-family: system-ui, sans-serif; }
$pin_css
  </style>
  <text class="hdr" x="0" y="16">repo</text>
  <text class="hdr" x="$PIN_DESC_X" y="16">description</text>
  <text class="hdr" x="$PIN_LANG_X" y="16">language</text>
  <text class="hdr" x="$CARD_W" y="16" text-anchor="end">stars</text>
  <line class="line" x1="0" y1="25.5" x2="$CARD_W" y2="25.5"/>
</svg>
EOF

	written=0
	while IFS= read -r -d '' p_idx &&
		IFS= read -r -d '' p_name &&
		IFS= read -r -d '' p_desc &&
		IFS= read -r -d '' p_stars &&
		IFS= read -r -d '' p_lang &&
		IFS= read -r -d '' p_color; do
		tok="${PIN_LIST[$p_idx]}"
		if [ -z "$p_name" ]; then
			echo "::warning::pinned repo '$tok' not found or not accessible, skipping" >&2
			continue
		fi
		p_file="$PINS_DIR/${tok//\//-}.svg"
		p_name_svg=$(xml_esc "$p_name")
		p_desc_svg=$(xml_esc "$p_desc")
		p_stars_fmt=$(kfmt "$p_stars")
		lang_svg=""
		if [ -n "$p_lang" ]; then
			p_lang_svg=$(xml_esc "$p_lang")
			lang_svg=$(printf '<circle cx="%d" cy="13" r="4.5" fill="#%s"/><text class="muted" x="%d" y="17">%s</text>' \
				$((PIN_LANG_X + 5)) "$p_color" $((PIN_LANG_X + 15)) "$p_lang_svg")
		fi

		row_line=""
		[ "$p_idx" -lt $(( ${#PIN_LIST[@]} - 1 )) ] &&
			row_line=$(printf '  <line class="line" x1="0" y1="31.5" x2="%d" y2="31.5" stroke-opacity="0.7"/>' "$CARD_W")

		cat >"$p_file" <<EOF
<svg width="$CARD_W" height="$PIN_H" viewBox="0 0 $CARD_W $PIN_H" fill="none" xmlns="http://www.w3.org/2000/svg" role="img" aria-label="$p_name_svg">
  <title>$p_name_svg</title>
  <style>
    text { font-family: system-ui, sans-serif; }
    .num { font-variant-numeric: tabular-nums; font-feature-settings: "tnum" 1; }
$pin_css
  </style>
  <defs>
    <symbol id="i-star" viewBox="0 0 16 16"><path fill-rule="evenodd" d="$STAR_PATH"/></symbol>
  </defs>
  <text class="name" x="0" y="17">$p_name_svg</text>
  <text class="desc" x="$PIN_DESC_X" y="17">$p_desc_svg</text>
  $lang_svg
  <use href="#i-star" class="star-icon" x="$PIN_STAR_X" y="6.5" width="13.5" height="13.5"/>
  <text class="stars num" x="$CARD_W" y="17" text-anchor="end">$p_stars_fmt</text>
$row_line
</svg>
EOF
		written=$((written + 1))
	done < <(jq -j --argjson count "${#PIN_LIST[@]}" --argjson max "$PIN_MAX_DESC" '
		range(0; $count) as $i
		| .data["pin_" + ($i | tostring)] as $r
		| (if $r == null then [($i | tostring), "", "", "0", "", "8b949e"]
		   else [
		     ($i | tostring),
		     $r.name,
		     (($r.description // "") | gsub("[\r\n\t]+"; " ") | if length > $max then .[0:($max - 1)] + "…" else . end),
		     ($r.stargazerCount | tostring),
		     ($r.primaryLanguage.name // ""),
		     (($r.primaryLanguage.color // "8b949e") | ltrimstr("#"))
		   ] end)
		| map(. + "\u0000") | add
	' <<<"$data")
	echo "wrote $written pins to $PINS_DIR"
fi

# ------------------------------------------------------------------ readme
if [ -n "$README_FILE" ]; then
	raw_base="https://raw.githubusercontent.com/$REPO_SLUG/$BRANCH"
	card_rel="${OUT_FILE##*/}"
	pins_rel="${PINS_DIR##*/}"
	nl=$'\n'
	block="<div align=\"center\">${nl}<img alt=\"${name_svg}'s GitHub Stats\" src=\"$raw_base/$card_rel\">${nl}"
	if [ "${#PIN_LIST[@]}" -gt 0 ]; then
		block+="<br><br>${nl}<img alt=\"pinned repositories\" src=\"$raw_base/$pins_rel/header.svg\"><br>${nl}"
		for i in "${!PIN_LIST[@]}"; do
			tok="${PIN_LIST[$i]}"
			if [[ $tok == */* ]]; then
				p_href="https://github.com/$tok" p_alt="${tok#*/}"
			else
				p_href="https://github.com/$USER_NAME/$tok" p_alt="$tok"
			fi
			[ -f "$PINS_DIR/${tok//\//-}.svg" ] || continue
			p_alt_esc=$(xml_esc "$p_alt")
			br="<br>"
			[ "$i" -eq $((${#PIN_LIST[@]} - 1)) ] && br=""
			block+="<a href=\"$p_href\"><img alt=\"$p_alt_esc\" src=\"$raw_base/$pins_rel/${tok//\//-}.svg\"></a>$br${nl}"
		done
	fi
	block+="</div>"

	if [ -f "$README_FILE" ] && grep -q '<!-- stats -->' "$README_FILE"; then
		tmp_readme="${README_FILE}.tmp"
		awk -v blk="$block" '
			BEGIN { skip = 0 }
			/<!-- stats -->/ { print; print blk; skip = 1; next }
			/<!-- \/stats -->/ { skip = 0; print; next }
			!skip { print }
		' "$README_FILE" >"$tmp_readme"
		mv "$tmp_readme" "$README_FILE"
	else
		printf '%s\n' "$block" >"$README_FILE"
	fi
	echo "wrote $README_FILE"
fi

echo "$name: ${values[*]} | busiest $busiest on $busiest_date" >&2
