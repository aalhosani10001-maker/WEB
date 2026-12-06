#!/bin/bash
# الاستخدام: run.sh task.json [session] [outdir]
# يشغّل المتصفح عن بعد، ينتظر، وينزّل النتيجة.
REPO=aalhosani10001-maker/WEB
TASK_FILE=$1; SESSION=${2:-default}; OUT=${3:-/home/claude/browse-out}
BEFORE=$(gh api "repos/$REPO/actions/workflows/web-browser.yml/runs?per_page=1" -q '.workflow_runs[0].id // 0')
jq -n --arg t "$(cat "$TASK_FILE")" \
  '{ref:"main",inputs:{task:$t}}' | \
  gh api -X POST "repos/$REPO/actions/workflows/web-browser.yml/dispatches" --input - || exit 1
for i in $(seq 1 20); do
  sleep 4
  RUN=$(gh api "repos/$REPO/actions/workflows/web-browser.yml/runs?per_page=1" -q '.workflow_runs[0].id')
  [ "$RUN" != "$BEFORE" ] && break
done
echo "run $RUN"
for i in $(seq 1 120); do
  S=$(gh api "repos/$REPO/actions/runs/$RUN" -q '.status+" "+(.conclusion//"")')
  case "$S" in completed*) break;; esac
  sleep 5
done
echo "status: $S"
AID=$(gh api "repos/$REPO/actions/runs/$RUN/artifacts" -q '.artifacts[0].id // empty')
rm -rf "$OUT"; mkdir -p "$OUT"
if [ -n "$AID" ]; then
  gh api "repos/$REPO/actions/artifacts/$AID/zip" > "$OUT/r.zip" && (cd "$OUT" && unzip -oq r.zip && rm r.zip)
  if [ -f "$OUT/out.enc" ]; then (cd "$OUT" && openssl pkeyutl -decrypt -inkey ~/.browser_priv.pem -pkeyopt rsa_padding_mode:oaep -in key.enc -out k.txt && openssl enc -d -aes-256-cbc -pbkdf2 -in out.enc -pass file:k.txt | tar xz && rm -f k.txt key.enc out.enc); fi
  ls "$OUT"; cat "$OUT/log.txt"
else
  JOB=$(gh api "repos/$REPO/actions/runs/$RUN/jobs" -q '.jobs[0].id')
  gh api "repos/$REPO/actions/jobs/$JOB/logs" 2>&1 | grep -iE "error|fail" | head -15
fi
