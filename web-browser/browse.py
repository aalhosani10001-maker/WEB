#!/usr/bin/env python3
"""متصفح عن بعد: يفتح موقعاً في متصفح حقيقي على خوادم جت هب وينفذ خطوات.

المدخل: ملف مهمة بصيغة جيسون:
{
  "url": "https://...",
  "device": "desktop" | "mobile",
  "lang": "ar",
  "steps": [
    {"do": "wait", "ms": 2000},
    {"do": "click", "text": "تسجيل الدخول"},
    {"do": "click", "selector": "#btn"},
    {"do": "type", "selector": "input[name=q]", "value": "..."},
    {"do": "press", "key": "Enter"},
    {"do": "scroll", "px": 1500},
    {"do": "goto", "url": "https://..."},
    {"do": "shot", "name": "after-login", "full": true},
    {"do": "eval", "js": "document.title"}
  ]
}
المخرجات في مجلد out: صور، نص الصفحة، الروابط، الشبكة، وسجل الخطوات.
"""
import json, sys, os, time, traceback
from playwright.sync_api import sync_playwright

task = json.load(open(sys.argv[1], encoding="utf-8"))
OUT = sys.argv[2] if len(sys.argv) > 2 else "out"
STATE = sys.argv[3] if len(sys.argv) > 3 else ""
os.makedirs(OUT, exist_ok=True)
log = []

def note(msg):
    log.append(msg)

def dump(page, tag):
    try:
        page.screenshot(path=f"{OUT}/{tag}.png", full_page=True)
    except Exception as e:
        note(f"تعذر تصوير {tag}: {e}")
    try:
        txt = page.inner_text("body")
    except Exception:
        txt = ""
    open(f"{OUT}/{tag}.txt", "w", encoding="utf-8").write(
        f"العنوان: {page.title()}\nالرابط: {page.url}\n\n{txt}")

with sync_playwright() as p:
    mobile = task.get("device") == "mobile"
    browser = p.chromium.launch(args=["--disable-blink-features=AutomationControlled"])
    ctx_args = dict(
        locale=task.get("lang", "ar-AE"),
        timezone_id="Asia/Dubai",
        user_agent=(
            "Mozilla/5.0 (iPhone; CPU iPhone OS 18_0 like Mac OS X) AppleWebKit/605.1.15 "
            "(KHTML, like Gecko) Version/18.0 Mobile/15E148 Safari/604.1" if mobile else
            "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 "
            "(KHTML, like Gecko) Chrome/131.0.0.0 Safari/537.36"),
        viewport={"width": 390, "height": 844} if mobile else {"width": 1440, "height": 900},
        device_scale_factor=2 if mobile else 1,
        is_mobile=mobile, has_touch=mobile,
    )
    if STATE and os.path.exists(STATE):
        ctx_args["storage_state"] = STATE
        note("تم تحميل الجلسة المحفوظة (تسجيل الدخول السابق)")
    ctx = browser.new_context(**ctx_args)
    page = ctx.new_page()

    requests = []
    page.on("response", lambda r: requests.append(
        f"{r.status} {r.request.resource_type} {r.url}"))
    page.on("console", lambda m: m.type == "error" and sum(1 for x in log if x.startswith("[وحدة")) < 5 and log.append(f"[وحدة التحكم] {m.text[:150]}"))

    try:
        note(f"فتح: {task['url']}")
        page.goto(task["url"], wait_until="domcontentloaded", timeout=60000)
        try:
            page.wait_for_load_state("networkidle", timeout=15000)
        except Exception:
            pass
        dump(page, "00-start")

        for i, s in enumerate(task.get("steps", []), 1):
            d = s.get("do")
            try:
                if d == "wait":
                    page.wait_for_timeout(s.get("ms", 2000))
                elif d == "click":
                    loc = page.locator(s["selector"]) if "selector" in s else page.get_by_text(s["text"], exact=s.get("exact", False))
                    loc.first.click(timeout=15000)
                    page.wait_for_timeout(s.get("after", 2000))
                elif d == "type":
                    page.locator(s["selector"]).first.fill(s["value"], timeout=15000)
                elif d == "press":
                    page.keyboard.press(s["key"])
                    page.wait_for_timeout(s.get("after", 2000))
                elif d == "scroll":
                    page.mouse.wheel(0, s.get("px", 1000))
                    page.wait_for_timeout(1000)
                elif d == "goto":
                    page.goto(s["url"], wait_until="domcontentloaded", timeout=60000)
                    page.wait_for_timeout(s.get("after", 3000))
                elif d == "shot":
                    page.screenshot(path=f"{OUT}/{i:02d}-{s.get('name','shot')}.png",
                                    full_page=s.get("full", False))
                elif d == "dump":
                    dump(page, f"{i:02d}-{s.get('name','page')}")
                elif d == "eval":
                    res = page.evaluate(s["js"])
                    open(f"{OUT}/{i:02d}-eval.json", "w", encoding="utf-8").write(
                        json.dumps(res, ensure_ascii=False, indent=1))
                note(f"خطوة {i} ({d}): تمت")
            except Exception as e:
                note(f"خطوة {i} ({d}): فشلت — {str(e).splitlines()[0]}")
                page.screenshot(path=f"{OUT}/{i:02d}-error.png")

        dump(page, "99-end")
        links = page.eval_on_selector_all(
            "a[href]", "els => els.map(e => (e.innerText||'').trim().slice(0,80) + ' | ' + e.href)")
        open(f"{OUT}/links.txt", "w", encoding="utf-8").write("\n".join(links))
        open(f"{OUT}/page.html", "w", encoding="utf-8").write(page.content())
        if STATE:
            ctx.storage_state(path=STATE)
    except Exception:
        note("خطأ عام:\n" + traceback.format_exc())
        try:
            dump(page, "99-error")
        except Exception:
            pass
    finally:
        open(f"{OUT}/network.txt", "w", encoding="utf-8").write("\n".join(requests))
        open(f"{OUT}/log.txt", "w", encoding="utf-8").write("\n".join(log))
        browser.close()
