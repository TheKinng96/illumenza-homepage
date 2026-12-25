"""What search engines and AI assistants read, checked in the built site.

Usage: python3 script/check-seo.py _site
Run by script/check-build.sh. Prints one line per problem; exits 1 if any.
"""
import html
import json
import pathlib
import re
import sys
import xml.etree.ElementTree as ET

SITE = pathlib.Path(sys.argv[1])
HOST = "https://illumenza.dev"
JAPANESE = re.compile(r"[\u3040-\u30ff\u4e00-\u9fff]")
problems = []


def check(ok, message):
    if not ok:
        problems.append(message)


def built(url):
    """The file GitHub Pages serves for a URL of this site."""
    path = url.removeprefix(HOST).split("#")[0].lstrip("/")
    return SITE / (path + "index.html" if path == "" or path.endswith("/") else path)


def attrs(tag):
    return {k: html.unescape(v) for k, v in re.findall(r'([\w:-]+)="([^"]*)"', tag)}


def head(page):
    tags = [attrs(t) for t in re.findall(r"<(?:meta|link)\b[^>]*>", page)]
    meta = {t.get("name") or t.get("property"): t["content"] for t in tags if "content" in t}
    canonical = [t["href"] for t in tags if t.get("rel") == "canonical"]
    languages = {t["hreflang"]: t["href"] for t in tags if "hreflang" in t}
    return meta, canonical, languages


def json_ld(page):
    blocks = re.findall(r'<script type="application/ld\+json">(.*?)</script>', page, re.S)
    return [json.loads(block) for block in blocks]


ALTERNATES = {"ja": HOST + "/", "en": HOST + "/en/", "x-default": HOST + "/"}

# The two homepages.
for url, lang in ((HOST + "/", "ja"), (HOST + "/en/", "en")):
    page = built(url).read_text(encoding="utf-8")
    meta, canonical, languages = head(page)
    title = html.unescape(re.search(r"<title>(.*?)</title>", page).group(1))
    check(canonical == [url], f"{url} canonical is {canonical}")
    check(languages == ALTERNATES, f"{url} hreflang is {languages}")
    check(meta["og:url"] == url, f"{url} og:url is {meta['og:url']}")
    check(meta["og:title"] == meta["twitter:title"] == title, f"{url} share titles differ from <title>")
    check(meta["og:description"] == meta["twitter:description"] == meta["description"],
          f"{url} share descriptions differ from the description")
    image = built(meta["og:image"]).read_bytes()
    check(len(image) < 300_000, f"{url} share picture is over 300 KB")
    size = tuple(int.from_bytes(image[i:i + 4], "big") for i in (16, 20))  # PNG header
    check(size == (1200, 630), f"{url} share picture is {size}, not 1200x630")
    check("noindex" not in page, f"{url} is noindex")

    blocks = json_ld(page)
    check(len(blocks) == 1, f"{url} has {len(blocks)} JSON-LD blocks")
    graph = {node["@type"]: node for node in blocks[0]["@graph"]}
    check(set(graph) == {"Organization", "WebSite", "ItemList"}, f"{url} JSON-LD holds {sorted(graph)}")
    apps = [entry["item"] for entry in graph["ItemList"]["itemListElement"]]
    check(len(apps) >= 1, f"{url} JSON-LD lists no apps")
    for app in apps:
        check(app["@type"] == "SoftwareApplication", f"{url} JSON-LD: {app['name']} is a {app['@type']}")
        # The structured data may state only what the page shows.
        check(f'href="{app["url"]}"' in page, f"{url} JSON-LD: {app['url']} is not linked on the page")
    linked = set(re.findall(r'<a class="btn" href="(https://[^"]+)"', page))
    check(linked == {app["url"] for app in apps}, f"{url} JSON-LD apps differ from the released apps {linked}")

    # Each page is in one language. On /en/, Japanese is left only in elements
    # marked lang="ja" and in the name of 会員ステージ.
    if lang == "en":
        body = re.sub(r"<!--.*?-->|<script.*?</script>", "", page[page.index("<body"):], flags=re.S)
        body = re.sub(r'<(\w+)[^>]* lang="ja"[^>]*>.*?</\1>', "", body, flags=re.S).replace("会員ステージ", "")
        left = [line.strip() for line in body.splitlines() if JAPANESE.search(line)]
        check(not left, f"{url} shows Japanese: {left[:3]}")

# Blog posts: an article cannot be modified before it is published.
for path in SITE.glob("blog/*/index.html"):
    for block in json_ld(path.read_text(encoding="utf-8")):
        if block["@type"] == "BlogPosting":
            check(block["datePublished"] <= block["dateModified"], f"{path} dateModified is before datePublished")

# Sitemap: every page exists, is indexable and is its own canonical.
NS = {"s": "http://www.sitemaps.org/schemas/sitemap/0.9", "x": "http://www.w3.org/1999/xhtml"}
entries = {}
for node in ET.parse(SITE / "sitemap.xml").getroot().findall("s:url", NS):
    url = node.findtext("s:loc", namespaces=NS)
    check(url not in entries, f"sitemap lists {url} twice")
    entries[url] = {link.get("hreflang"): link.get("href") for link in node.findall("x:link", NS)}
    if not built(url).is_file():
        problems.append(f"sitemap lists {url}, which was not built")
        continue
    page = built(url).read_text(encoding="utf-8")
    check('content="noindex"' not in page, f"sitemap lists {url}, which is noindex")
    check(head(page)[1] in ([], [url]), f"sitemap lists {url}, whose canonical is {head(page)[1]}")
for url in (HOST + "/", HOST + "/en/"):
    check(entries.get(url) == ALTERNATES, f"sitemap alternates of {url} are {entries.get(url)}")

# robots.txt stays open.
check("Disallow" not in (SITE / "robots.txt").read_text(encoding="utf-8"), "robots.txt disallows something")

# llms.txt: https://llmstxt.org
llms = (SITE / "llms.txt").read_text(encoding="utf-8")
lines = llms.splitlines()
check(lines[0] == "# Illumenza", f"llms.txt starts with {lines[0]!r}")
check(lines[2].startswith("> "), "llms.txt has no summary under its title")
check("\n\n\n" not in llms, "llms.txt has stray blank lines")
for url in re.findall(rf"\]\(({re.escape(HOST)}[^)]*)\)", llms):
    check(built(url).is_file(), f"llms.txt links {url}, which was not built")
check(len(re.findall(rf"\]\({re.escape(HOST)}/blog/[^)]+\): ", llms)) == 10, "llms.txt does not list ten new posts")

for problem in problems:
    print(f"  SEO   {problem}")
sys.exit(1 if problems else 0)
