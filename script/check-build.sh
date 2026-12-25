#!/usr/bin/env bash
# Test harness for the blog. Builds the site, then asserts on _site/ output.
# Usage: script/check-build.sh
set -euo pipefail

cd "$(dirname "$0")/.."

failures=0
pass() { printf '  PASS  %s\n' "$1"; }
fail() { printf '  FAIL  %s\n' "$1"; failures=1; }

check_file() {
  if [ -f "$1" ]; then pass "exists: $1"; else fail "missing: $1"; fi
}

# check_contains <file> <fixed-string>
check_contains() {
  if [ ! -f "$1" ]; then fail "missing: $1"; return; fi
  if grep -qF -- "$2" "$1"; then pass "$1 contains: $2"; else fail "$1 missing: $2"; fi
}

# Used by blog checks added in later tasks.
# check_absent <file> <fixed-string>
check_absent() {
  if [ ! -f "$1" ]; then fail "missing: $1"; return; fi
  if grep -qF -- "$2" "$1"; then fail "$1 unexpectedly contains: $2"; else pass "$1 free of: $2"; fi
}

# check_no_file <path> — asserts a retired file has not come back.
check_no_file() {
  if [ -e "$1" ]; then fail "should not exist: $1"; else pass "absent: $1"; fi
}

echo "== building =="
bundle exec jekyll build --trace

# Posts with `hidden: true` are published (reachable by URL) but unlisted:
# kept out of every listing, feed, the sitemap and other posts' navigation.
# Every count and "newest post" below is taken over the listed posts only.
HIDDEN_POSTS=$(grep -l '^hidden: true' _posts/*.md 2>/dev/null || true)
listed_posts() {
  for f in _posts/*.md; do
    grep -q '^hidden: true' "$f" || echo "$f"
  done
}

echo "== existing pages pass through unchanged =="
# The homepage is deliberately excluded: it is rendered from _layouts/home.html
# and is checked separately below. Every other pre-existing page
# has no front matter, so Jekyll must copy it byte-for-byte.
for f in privacy/index.html tokushoho/index.html contact-us/index.html \
         coupon/contact-us/index.html coupon/uninstall/index.html \
         points/contact-us/index.html mostra/contact-us/index.html; do
  if diff -q "$f" "_site/$f" >/dev/null 2>&1; then
    pass "unchanged: $f"
  else
    fail "MODIFIED BY BUILD: $f"
  fi
done

echo "== homepages unchanged outside the Liquid sections =="
# / and /en/ are rendered from _layouts/home.html, so they cannot be
# byte-identical to it. Everything outside the head, products and blog markers
# still must be, once each `{% if en %}…{% else %}…{% endif %}` is resolved to
# the page's language: do that to the layout, cut the marked regions from both
# sides, then diff the remainder. The layout's opening comment and assigns, down
# to <html>, render to nothing and are cut too.
strip_dynamic() {
  sed -e '/head-section:start/,/head-section:end/d' \
      -e '/products-section:start/,/products-section:end/d' \
      -e '/blog-section:start/,/blog-section:end/d' "$1" | sed -n '/^<html/,$p'
}
# layout_in <1 for English, 2 for Japanese> <page url>
layout_in() {
  strip_dynamic _layouts/home.html \
    | perl -pe "s/\{% if en %\}(.*?)\{% else %\}(.*?)\{% endif %\}/\$$1/g; s#\{\{ page\.url \}\}#$2#g"
}
check_home() {
  if diff <(layout_in "$2" "$3") <(strip_dynamic "$1"); then
    pass "$1 matches _layouts/home.html outside the Liquid sections"
  else
    fail "$1 DIFFERS from _layouts/home.html outside the Liquid sections — Liquid altered static markup"
  fi
}
check_home _site/index.html 2 /
check_home _site/en/index.html 1 /en/

echo "== static assets copied =="
check_file _site/css/forms.css
check_file _site/js/form-renderer.js
check_file _site/js/forms-config.js
# The language switch is a link between / and /en/ now, not a script.
check_no_file _site/js/main.js
check_file _site/js/home.js
check_file _site/css/home.css
check_file _site/js/footer-year.js
check_file _site/js/particles-simple.js
check_file _site/images/logo-full.png
check_file _site/images/logo-short.png
check_file _site/images/points.webp
check_contains _site/CNAME "illumenza.dev"

echo "== build artifacts not leaked into output =="
for leaked in _site/Gemfile _site/Gemfile.lock _site/mise.toml _site/README.html _site/docs _site/script; do
  if [ -e "$leaked" ]; then fail "leaked into _site: $leaked"; else pass "not in _site: $leaked"; fi
done

echo "== layouts exist =="
check_file _layouts/default.html
check_file _layouts/post.html
check_contains _layouts/default.html 'cdn.tailwindcss.com?plugins=typography'
check_contains _layouts/default.html "G-PD4WWX28GL"
check_contains _layouts/default.html '#0066CC'
check_contains _layouts/default.html 'application/rss+xml'
# The points CTA is in the layout so no post can ship without it.
check_contains _layouts/post.html 'https://points.illumenza.dev'

echo "== first post renders =="
POST=_site/blog/colorme-points-5-decisions/index.html
check_file "$POST"
check_contains "$POST" "<h1"
check_contains "$POST" "ショップマイル"
# Derived from the source rather than pinned: publication dates were spread
# across a range once already, and a hardcoded date turns that into a gate
# failure instead of what it is — a content edit.
FIRST_DATE=$(grep -m1 '^date:' _posts/*colorme-points-5-decisions.md | awk '{print $2}')
check_contains "$POST" "<time datetime=\"$FIRST_DATE"
check_contains "$POST" 'rel="canonical" href="https://illumenza.dev/blog/colorme-points-5-decisions/"'
check_contains "$POST" 'property="og:type" content="article"'
check_contains "$POST" 'property="og:image" content="https://illumenza.dev/images/points.webp"'
check_contains "$POST" '"@type": "BlogPosting"'
check_contains "$POST" 'https://points.illumenza.dev'
# Content rule: forbidden fabricated-social-proof vocabulary.
check_absent "$POST" "導入事例"
check_absent "$POST" "お客様の声"
# No UTM in post content or CTA — the mails app adds those.
check_absent "$POST" "utm_"
# Posts read on a plain white page. The ambient particle background belongs to
# every other page; asserted both ways so the exemption cannot silently widen
# to the whole site or quietly disappear from posts.
check_absent "$POST" "particle-canvas"
check_absent "$POST" "particles-simple.js"
check_absent "$POST" "bg-white/95"  # the translucent card; the nav keeps its own backdrop-blur

echo "== /blog/ list page =="
LIST=_site/blog/index.html
# The list keeps the ambient background — only post pages drop it.
check_contains "$LIST" "particle-canvas"
check_file "$LIST"
# The list paginates at 10 per page, so asserting one specific slug appears on
# page 1 only held while fewer than ten posts existed. Assert the page is
# populated instead, and that the oldest post is reachable somewhere in the
# paginated set — which is the property that actually matters.
LIST_POSTS=$(grep -oE 'href="/blog/[a-z0-9-]+/"' "$LIST" | sort -u | wc -l | tr -d ' ')
if [ "$LIST_POSTS" -ge 1 ]; then
  pass "$LIST lists $LIST_POSTS post link(s)"
else
  fail "$LIST rendered no post links"
fi
if grep -rqF -- 'colorme-points-5-decisions' _site/blog/index.html _site/blog/page*/index.html 2>/dev/null; then
  pass "oldest post reachable from a /blog/ page"
else
  fail "oldest post missing from every /blog/ page"
fi
check_contains "$LIST" "記事"
check_contains "$LIST" 'rel="canonical" href="https://illumenza.dev/blog/"'
check_contains "$LIST" 'property="og:type" content="website"'
# paginator must be wired up, not just a plain post loop
if grep -qE 'data-paginator="[0-9]+"' "$LIST"; then
  pass "$LIST paginator active"
else
  fail "$LIST paginator inactive (jekyll-paginate did not run — check plugin + filename)"
fi

echo "== /blog/ filter and search =="
# The filter bar reaches every post, not just the ten on page 1, so it reads a
# JSON index. If that index silently loses posts, search quietly stops finding
# them — assert its length against _posts/ rather than merely that it parses.
ARTICLES=_site/blog/articles.json
check_file "$ARTICLES"
ARTICLE_N=$(grep -o '"url":"/blog/' "$ARTICLES" | wc -l | tr -d ' ')
POST_N=$(listed_posts | wc -l | tr -d ' ')
if [ "$ARTICLE_N" = "$POST_N" ]; then
  pass "articles.json holds all $POST_N listed posts"
else
  fail "articles.json holds $ARTICLE_N entries but _posts/ has $POST_N"
fi
if python3 -c "import json,sys; json.load(open('$ARTICLES'))" 2>/dev/null; then
  pass "articles.json parses as JSON"
else
  fail "articles.json is not valid JSON"
fi
check_contains "$ARTICLES" '"sectionLabel"'
check_file _site/js/blog-filter.js
check_contains "$LIST" 'id="blog-search"'
check_contains "$LIST" 'id="blog-results"'
check_contains "$LIST" 'id="blog-static"'
check_contains "$LIST" '/js/blog-filter.js'
# The fallback app links must stay real links. They are the whole no-JS story:
# without the href a reader with JavaScript off loses every route into an app's
# articles, because the popover triggers that replace them need JavaScript.
# `hidden` must beat Tailwind's display utilities. Without this rule an element
# carrying both `hidden` and `flex` stays displayed, because [hidden] is only a
# user-agent rule. That shipped once: the no-JS fallback links kept their space
# in the flex row and squeezed the search box from 391px to 41px.
check_contains _layouts/default.html '[hidden] { display: none !important; }'
check_contains "$LIST" 'id="blog-filter-fallback"'
check_contains "$LIST" 'href="/blog/points/" data-app="points"'
check_contains "$LIST" 'href="/blog/coupon/" data-app="coupon"'
check_contains "$LIST" 'href="/blog/reviews/" data-app="reviews"'
# Both popovers must ship their options server-side, so opening one never waits
# on articles.json, and must be listboxes rather than divs with click handlers.
check_contains "$LIST" 'id="blog-panel-app"'
check_contains "$LIST" 'id="blog-panel-section"'
LISTBOX_OPTS=$(grep -c 'role="option"' "$LIST" || true)
# 1 + 3 apps, then 1 + every app/section pair that has posts (currently 18).
if [ "$LISTBOX_OPTS" -ge 22 ]; then
  pass "$LIST ships $LISTBOX_OPTS listbox options"
else
  fail "$LIST ships $LISTBOX_OPTS listbox options, expected at least 22"
fi
# Every section option carries its app: section keys are shared across apps, so
# a bare section is ambiguous and the option has to set both.
BARE_SECTION=$(grep -o 'data-section="[a-z-]\+"[^>]*' "$LIST" | grep -cv 'data-app=' || true)
if [ "$BARE_SECTION" = "0" ]; then
  pass "every section option names its app"
else
  fail "$BARE_SECTION section options have no data-app"
fi
# The band is the filter's own register; it breaks out of the reading column.
check_contains "$LIST" 'bg-brand-light'
# The 19-pill chip bar is gone.
check_absent "$LIST" 'id="blog-section-chips"'
# Cards carry one section chip, not three tag pills.
check_absent "$LIST" '/blog/tags/#'
# Every app/section pair in use must have a built page, because that is where
# the card chip points. Without this a new pair ships a chip that 404s for any
# reader with JavaScript off.
MISSING_PAIRS=0
for f in _posts/*.md; do
  a=$(awk '/^app:/{print $2; exit}' "$f")
  sec=$(awk '/^section:/{print $2; exit}' "$f")
  [ -n "$a" ] && [ -n "$sec" ] || continue
  if [ ! -f "_site/blog/$a/$sec/index.html" ]; then
    fail "no page for $a/$sec (chip would 404)"; MISSING_PAIRS=$((MISSING_PAIRS+1))
  fi
done
if [ "$MISSING_PAIRS" = "0" ]; then
  pass "every app/section pair has a built page"
fi

echo "== 記事ガイド cards =="
# Guide entries used to be a bare text link with the summary sitting outside
# it, so only the title line was tappable. Every entry is now a card whose
# whole area is the hit target, via the same stretched-link idiom as /blog/.
GUIDE=_site/blog/points-guide/index.html
check_file "$GUIDE"
GUIDE_CARDS=$(grep -c "after:absolute after:inset-0" "$GUIDE" || true)
if [ "$GUIDE_CARDS" -ge 29 ]; then
  pass "$GUIDE has $GUIDE_CARDS stretched-link cards"
else
  fail "$GUIDE has $GUIDE_CARDS stretched-link cards, expected at least 29"
fi
# The old shape: a summary in a sibling <span> that was not part of the link.
check_absent "$GUIDE" 'class="text-sm text-gray-500 block"'

echo "== homepage article cards name their app =="
# The rows mix the apps and the titles rarely name one, so every row must carry
# its app badge. Counted against the rows themselves rather than asserting a
# fixed number — the section renders up to four, depending on how many posts
# exist.
HOME_CARDS=$(grep -c 'data-home-article' _site/index.html || true)
HOME_BADGES=$(grep -c 'data-app-badge' _site/index.html || true)
if [ "$HOME_CARDS" = "$HOME_BADGES" ]; then
  pass "all $HOME_CARDS homepage article card(s) carry an app badge"
else
  fail "_site/index.html has $HOME_CARDS article card(s) but $HOME_BADGES app badge(s)"
fi

echo "== internal article links resolve =="
# Articles cross-reference each other heavily. A link to a post that is not in
# this build is a 404 that nothing else catches — the page renders fine, the
# gate was green, and only a reader finds it.
broken=0
# Strip image paths first: /images/blog/<slug>/foo.webp contains a "/blog/<slug>/"
# substring, which this check would otherwise read as an article link.
for u in $(sed 's#/images/blog/[a-z0-9-]*/##g' _posts/*.md | grep -oh "/blog/[a-z0-9-]*/" | sort -u); do
  case "$u" in
    /blog/tags/|/blog/points/|/blog/coupon/|/blog/points-guide/) continue ;;
  esac
  if [ ! -f "_site${u}index.html" ]; then
    fail "a post links ${u} but it was not built"
    broken=1
  fi
done
if [ "$broken" = "0" ]; then pass "every /blog/ link in _posts/ resolves"; fi
echo "== CTA matches the article's app =="
# Every Coupon article used to close with a Points CTA — a different product,
# and the one that cannot be installed yet. Asserted per app, both directions.
COUPON_POST=$(ls -1 _posts/*coupon-metrics.md | head -1)
COUPON_URL="_site/blog/$(basename "$COUPON_POST" .md | sed 's/^[0-9-]\{11\}//')/index.html"
check_contains "$COUPON_URL" "https://coupon.illumenza.dev"
check_absent  "$COUPON_URL" "https://points.illumenza.dev"
check_contains "$POST" "https://points.illumenza.dev"
check_absent  "$POST" "https://coupon.illumenza.dev"
# And no Coupon article anywhere may link the Points app.
leaked=0
for f in _posts/*.md; do
  grep -q "^app: coupon" "$f" || continue
  slug=$(basename "$f" .md | sed 's/^[0-9-]\{11\}//')
  if grep -q "points.illumenza.dev" "_site/blog/$slug/index.html" 2>/dev/null; then
    fail "coupon article $slug links the Points app"; leaked=1
  fi
done
if [ "$leaked" = "0" ]; then pass "no Coupon article links the Points app"; fi

echo "== RSS feed (mails app contract) =="
FEED=_site/blog/feed.xml
check_file "$FEED"
check_contains "$FEED" '<?xml version="1.0" encoding="UTF-8"?>'
check_contains "$FEED" '<rss version="2.0"'
check_contains "$FEED" "<title>Illumenza の記事</title>"
check_contains "$FEED" "<link>https://illumenza.dev/blog/</link>"
check_contains "$FEED" "<language>ja</language>"
check_contains "$FEED" 'rel="self"'
# The mails app contract is that every item carries link, guid, pubDate and
# description — not that any particular post is present. The feed is capped at
# 50 items, so pinning the *oldest* post broke the moment the 51st was
# published. Derive from the newest instead, which is always in the feed, and
# assert the per-item fields by count.
NEWEST_SLUG=$(listed_posts | sort | tail -1 | sed 's#_posts/[0-9-]\{11\}##;s#\.md$##')
check_contains "$FEED" "<link>https://illumenza.dev/blog/${NEWEST_SLUG}/</link>"
check_contains "$FEED" "<guid isPermaLink=\"true\">https://illumenza.dev/blog/${NEWEST_SLUG}/</guid>"
FEED_ITEMS=$(grep -c "<item>" "$FEED" || true)
for field in pubDate description guid; do
  n=$(grep -c "<$field" "$FEED" || true)
  if [ "$n" -ge "$FEED_ITEMS" ]; then
    pass "$FEED: all $FEED_ITEMS item(s) carry <$field>"
  else
    fail "$FEED has $FEED_ITEMS item(s) but only $n <$field>"
  fi
done
check_contains "$FEED" "<category>ショップマイル</category>"
# No leaked front matter, no UTM (mails app appends those).
check_absent "$FEED" "layout:"
check_absent "$FEED" "utm_"
# Feed must be well-formed XML.
if python3 -c "import xml.dom.minidom,sys; xml.dom.minidom.parse('$FEED')" 2>/dev/null; then
  pass "$FEED is well-formed XML"
else
  fail "$FEED is NOT well-formed XML"
fi

echo "== post navigation (section-scoped) =="
# Every post must declare a section, and its prev/next must stay inside it.
# Chronological neighbours are useless here — posts were published in bulk, so
# date order jumps between unrelated subjects.
nav_fail=0
for src in _posts/*.md; do
  slug=$(basename "$src" .md | sed -E 's/^[0-9]{4}-[0-9]{2}-[0-9]{2}-//')
  sect=$(grep -m1 '^section: ' "$src" | sed 's/^section: //' | tr -d '\r')
  if [ -z "$sect" ]; then fail "$src has no section:"; nav_fail=1; continue; fi
  out="_site/blog/$slug/index.html"
  if [ ! -f "$out" ]; then fail "missing built post: $out"; nav_fail=1; continue; fi
  if ! grep -qF -- 'aria-label="同じテーマの記事"' "$out"; then
    fail "$slug rendered no section nav"; nav_fail=1; continue
  fi
  navhtml=$(awk '/aria-label="同じテーマの記事"/{f=1} f' "$out")
  for target in $(printf '%s' "$navhtml" | grep -oE 'href="/blog/[a-z0-9-]+/"' | sed -E 's|href="/blog/([a-z0-9-]+)/"|\1|' | sort -u); do
    if [ "$target" = "points-guide" ]; then continue; fi
    tsrc=$(ls _posts/*-"$target".md 2>/dev/null | head -1 || true)
    [ -z "$tsrc" ] && { fail "$slug links to unknown post $target"; nav_fail=1; continue; }
    tsect=$(grep -m1 '^section: ' "$tsrc" | sed 's/^section: //' | tr -d '\r')
    if [ "$tsect" != "$sect" ]; then
      fail "$slug ($sect) navigates to $target ($tsect) — nav must stay in section"
      nav_fail=1
    fi
  done
done
if [ "$nav_fail" -eq 0 ]; then pass "every post declares a section and navigates within it"; fi

echo "== section filter pages =="
# Derived from the posts themselves, not from _data/sections.yml: every
# (app, section) pair that actually has posts must have a filter page at
# /blog/<app>/<section>/ listing only those posts. Deriving it from posts means
# adding a section for one app does not demand an empty page for every other.
filter_fail=0
check_file _site/blog/points/index.html
pairs=$(for f in _posts/*.md; do
          a=$(sed -n 's/^app: //p' "$f" | head -1)
          s=$(sed -n 's/^section: //p' "$f" | head -1)
          if [ -n "$a" ] && [ -n "$s" ]; then printf '%s %s\n' "$a" "$s"; fi
        done | sort -u)
while read -r app sect; do
  if [ -z "$app" ]; then continue; fi
  page="_site/blog/$app/$sect/index.html"
  if [ ! -f "$page" ]; then
    fail "missing filter page for $app/$sect: $page"
    filter_fail=1
    continue
  fi
  for target in $(grep -oE 'href="/blog/[a-z0-9-]+/"' "$page" | sed -E 's|href="/blog/([a-z0-9-]+)/"|\1|' | sort -u); do
    tsrc=$(ls _posts/*-"$target".md 2>/dev/null | head -1 || true)
    if [ -z "$tsrc" ]; then continue; fi
    tsect=$(sed -n 's/^section: //p' "$tsrc" | head -1)
    tapp=$(sed -n 's/^app: //p' "$tsrc" | head -1)
    if [ "$tsect" != "$sect" ] || [ "$tapp" != "$app" ]; then
      fail "filter page $app/$sect lists $target ($tapp/$tsect)"
      filter_fail=1
    fi
  done
done <<< "$pairs"
# Points sections are also linked from the article guide.
for sect in $(printf '%s\n' "$pairs" | awk '$1=="points"{print $2}' | sort -u); do
  if ! grep -qF -- "/blog/points/$sect/" blog/points-guide/index.html; then
    fail "article guide does not link to /blog/points/$sect/"
    filter_fail=1
  fi
done
if [ "$filter_fail" -eq 0 ]; then
  pass "every app/section pair with posts has a filter page listing only its own posts"
fi

echo "== sitemap + robots =="
SM=_site/sitemap.xml
check_file "$SM"
check_contains "$SM" "<loc>https://illumenza.dev/</loc>"
check_contains "$SM" "<loc>https://illumenza.dev/blog/</loc>"
check_contains "$SM" "<loc>https://illumenza.dev/blog/colorme-points-5-decisions/</loc>"
check_contains "$SM" "<loc>https://illumenza.dev/blog/tags/</loc>"
check_contains "$SM" "<loc>https://illumenza.dev/contact-us/</loc>"
check_contains "$SM" "<loc>https://illumenza.dev/points/contact-us/</loc>"
# Feed is not a page; must not appear. Neither should the wrong host.
check_absent "$SM" "feed.xml"
check_absent "$SM" "thekinng96.github.io"
check_absent "$SM" "layout:"
if python3 -c "import xml.dom.minidom,sys; xml.dom.minidom.parse('$SM')" 2>/dev/null; then
  pass "$SM is well-formed XML"
else
  fail "$SM is NOT well-formed XML"
fi
# Filter pages must be in the sitemap. They were silently absent once when a
# Liquid for-loop took a filter inline and rendered nothing.
SM_FILTERS=$(grep -cE '<loc>https://illumenza.dev/blog/(points|coupon)/[a-z-]+/</loc>' "$SM" || true)
if [ "$SM_FILTERS" -ge 1 ]; then
  pass "$SM lists $SM_FILTERS filter page(s)"
else
  fail "$SM lists no filter pages — check the sections loop"
fi
check_contains _site/robots.txt "Sitemap: https://illumenza.dev/sitemap.xml"
check_absent _site/robots.txt "thekinng96.github.io"
check_contains _site/robots.txt "Allow: /"

echo "== app index pages link only to built sections =="
# /blog/points/ walked every section in _data/sections.yml, including Coupon's,
# and rendered a 0件 card for each — six links to pages that are never built.
# Resolve every section link these pages emit rather than trusting the loop.
for app in points coupon; do
  APP_INDEX="_site/blog/$app/index.html"
  check_file "$APP_INDEX"
  if grep -qF -- '>0件<' "$APP_INDEX"; then
    fail "$APP_INDEX renders an empty section card"
  else
    pass "$APP_INDEX renders no empty section cards"
  fi
  broken=0
  for href in $(grep -oE "/blog/$app/[a-z-]+/" "$APP_INDEX" | sort -u); do
    if [ ! -f "_site${href}index.html" ]; then
      fail "$APP_INDEX links $href but _site${href}index.html was not built"
      broken=1
    fi
  done
  if [ "$broken" = "0" ]; then pass "$APP_INDEX section links all resolve"; fi
done

echo "== tag index =="
TAGS=_site/blog/tags/index.html
check_file "$TAGS"
check_contains "$TAGS" "ショップマイル"
check_contains "$TAGS" "ロイヤルティ"
check_contains "$TAGS" "カラーミーショップ"
check_contains "$TAGS" "colorme-points-5-decisions"
check_contains "$TAGS" 'rel="canonical" href="https://illumenza.dev/blog/tags/"'
# Anchors referenced from post/list pages must exist on this page.
check_contains "$TAGS" 'id="ショップマイル"'
check_contains "$TAGS" 'id="ロイヤルティ"'
check_contains "$TAGS" 'id="カラーミーショップ"'
DUPES=$(grep -oE '<section id="[^"]*"' "$TAGS" | sort | uniq -d)
if [ -z "$DUPES" ]; then pass "no duplicate tag anchor ids"; else fail "duplicate tag anchor ids: $DUPES"; fi

echo "== homepage links to blog =="
check_contains _site/index.html 'href="/blog/"'
# The homepage must stay bilingual: one page per language, each linking the
# other, both from the one layout.
check_contains _site/index.html '<html lang="ja">'
check_contains _site/index.html '<a id="lang-toggle" href="/en/"'
check_contains _site/en/index.html '<html lang="en">'
check_contains _site/en/index.html '<a id="lang-toggle" href="/"'
check_contains index.html 'layout: home'
check_contains en/index.html 'layout: home'
check_absent _site/index.html 'layout: home'

echo "== search engines and AI assistants =="
# Meta tags, hreflang, structured data, sitemap targets, llms.txt.
if python3 script/check-seo.py _site; then
  pass "SEO checks"
else
  fail "SEO checks (see the lines above)"
fi

echo "== homepage blog section =="
HOME=_site/index.html
check_contains "$HOME" 'id="blog"'
# The section renders the newest four posts, so asserting one specific slug
# only held while that post was among them. Assert the section is
# populated instead — a gate that fails every time you publish is a gate people
# start ignoring.
HOME_POSTS=$(grep -oE 'href="/blog/[a-z0-9-]+/"' "$HOME" | sort -u | wc -l | tr -d ' ')
if [ "$HOME_POSTS" -ge 1 ]; then
  pass "$HOME lists $HOME_POSTS post link(s) in the blog section"
else
  fail "$HOME blog section rendered no post links"
fi
check_contains "$HOME" 'すべての記事を見る'
check_contains _site/en/index.html 'Read all articles'
# No unrendered Liquid may reach the published pages.
for page in "$HOME" _site/en/index.html _site/llms.txt; do
  check_absent "$page" '{{'
  check_absent "$page" '{%'
done
# The pre-existing homepage must survive Liquid rendering intact.
check_contains "$HOME" 'G-PD4WWX28GL'
check_contains "$HOME" 'id="products"'
check_contains "$HOME" 'id="contact"'

echo "== homepage app strips =="
# Every app in _data/home_apps.yml renders one strip, and every image, video and
# poster it names is in the build.
STRIPS=$(grep -c '<article class="d ' "$HOME" || true)
APPS=$(grep -c '^- key:' _data/home_apps.yml || true)
if [ "$STRIPS" = "$APPS" ] && [ "$APPS" -ge 1 ]; then
  pass "$HOME renders all $APPS app strips"
else
  fail "$HOME renders $STRIPS strips but _data/home_apps.yml has $APPS apps"
fi
for media in $(grep -oE '/images/home/[a-z0-9-]+\.[a-z0-9]+' "$HOME" | sort -u); do
  check_file "_site$media"
done
# The recordings load only when a strip opens.
check_absent "$HOME" 'preload="metadata"'
check_absent "$HOME" 'preload="auto"'

echo "== blog list design =="
# Footer pinned to the viewport bottom on short pages: body is a full-height
# flex column and main takes the slack.
check_contains "$LIST" 'min-h-screen flex flex-col'
check_contains "$LIST" '<main class="flex-1'
# Whole card clickable: the title link's ::after stretches over the card.
check_contains "$LIST" "after:absolute after:inset-0"
# The section chip must stay above that overlay, or it becomes unclickable —
# the stretched ::after covers the whole card including the chip's own box.
check_contains "$LIST" '<p class="relative z-10">'
CHIP_N=$(grep -c 'class="relative z-10"' "$LIST" || true)
if [ "$CHIP_N" -ge 8 ]; then
  pass "$LIST has $CHIP_N section chips above the card overlay"
else
  fail "$LIST has $CHIP_N section chips, expected one per card"
fi
# Reading time is derived from body length.
check_contains "$LIST" '分で読めます'
check_contains "$POST" '分で読めます'
# Post body supports images: prose styling plus optional hero.
check_contains "$POST" 'prose-img:rounded-lg'
# The list thumbnail must not fall back to ogImage — a wide social card
# square-cropped mangles its subject.
check_absent blog/index.html 'post.ogImage'

# ---- Blog checks below are added by later tasks ----

echo "== hidden (unlisted) posts =="
# A `hidden: true` post must be built and reachable by its URL, carry noindex,
# and appear in no listing: not the homepage, /blog/ pages, feeds, the search
# index, the sitemap, tag/section pages, nor any listed post's page. Hidden
# posts may link each other, so only listed posts' pages are scanned.
if [ -z "$HIDDEN_POSTS" ]; then
  pass "no hidden posts in this build"
else
  LISTED_PAGES=$(for f in $(listed_posts); do
    printf '_site/blog/%s/index.html\n' "$(basename "$f" .md | sed -E 's/^[0-9]{4}-[0-9]{2}-[0-9]{2}-//')"
  done)
  LISTINGS=$(ls _site/index.html _site/blog/index.html _site/blog/page*/index.html \
    _site/blog/feed.xml _site/blog/*/feed.xml _site/blog/articles.json _site/sitemap.xml \
    _site/blog/tags/index.html _site/blog/*/index.html _site/blog/*/*/index.html 2>/dev/null \
    | grep -vxF -f <(printf '%s\n' $LISTED_PAGES) || true)
  for src in $HIDDEN_POSTS; do
    slug=$(basename "$src" .md | sed -E 's/^[0-9]{4}-[0-9]{2}-[0-9]{2}-//')
    page="_site/blog/$slug/index.html"
    check_file "$page"
    check_contains "$page" '<meta name="robots" content="noindex">'
    leaks=$(grep -lF -- "/blog/$slug/" $LISTINGS $LISTED_PAGES 2>/dev/null | grep -vxF "$page" \
      | while read -r hit; do
          # another hidden post may link it
          hs=$(echo "$hit" | sed -E 's#_site/blog/([a-z0-9-]+)/index.html#\1#')
          printf '%s\n' $HIDDEN_POSTS | grep -q -- "-$hs.md$" || echo "$hit"
        done || true)
    if [ -z "$leaks" ]; then
      pass "hidden post $slug is unlisted everywhere"
    else
      fail "hidden post $slug leaks into: $(echo "$leaks" | tr '\n' ' ')"
    fi
  done
fi
# Listed posts must not carry noindex.
check_absent "$POST" 'content="noindex"'

echo "== authoring pipeline docs =="
check_file docs/blog-authoring.md
check_file .claude/commands/blog-post.md
# The backlog moved to the illumenza-brain vault, where each topic is a note
# carrying status and a link to its published post. Asserting absence rather
# than just deleting it stops the flat list being recreated here and quietly
# becoming a second, diverging source of truth.
check_no_file docs/blog-topics.md
# The forbidden-content rule must be stated in both the doc and the command.
check_contains docs/blog-authoring.md "導入事例"
check_contains .claude/commands/blog-post.md "導入事例"
check_contains .claude/commands/blog-post.md "points.illumenza.dev"
check_contains docs/blog-authoring.md "/blog/feed.xml"
# 会員 is the term for a shop's registered customer; メンバー is not. The two
# exceptions are labels the admin UI itself shows — the メンバーエンゲージメント
# tab, and a screenshot caption quoting 「メンバーには非表示」 — so the check
# allows those two posts and fails on メンバー anywhere else.
stray_member=$(grep -l 'メンバー' _posts/*.md 2>/dev/null \
  | grep -v '_posts/2026-06-01-points-insights-dormant.md' \
  | grep -v '_posts/2026-04-15-points-redemption-design.md' || true)
if [ -n "$stray_member" ]; then
  fail "メンバー should be 会員 in: $(echo "$stray_member" | tr '\n' ' ')"
else
  pass "_posts use 会員, not メンバー"
fi

# docs/ and .claude/ are excluded from the build.
for leaked in _site/docs _site/.claude; do
  if [ -e "$leaked" ]; then fail "leaked into _site: $leaked"; else pass "not in _site: $leaked"; fi
done

echo
if [ "$failures" -eq 0 ]; then echo "ALL CHECKS PASSED"; else echo "CHECKS FAILED"; exit 1; fi
