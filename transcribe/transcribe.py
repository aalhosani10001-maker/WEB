# تفريغ الصوت العربي بتوقيت كل كلمة — يعمل على خوادم جت هب
# الاستخدام: python transcribe.py input_audio outdir [lang] [model] [separate]
import sys, json, os, subprocess
src, out = sys.argv[1], sys.argv[2]
lang = sys.argv[3] if len(sys.argv) > 3 else "ar"
model_name = sys.argv[4] if len(sys.argv) > 4 else "large-v3"
separate = (sys.argv[5] if len(sys.argv) > 5 else "1") == "1"
os.makedirs(out, exist_ok=True)
subprocess.run(["ffmpeg", "-v", "error", "-y", "-i", src, "-ac", "1", "-ar", "16000", "mix.wav"], check=True)
audio = "mix.wav"
if separate:  # عزل صوت المغني عن الموسيقى
    try:
        subprocess.run(["ffmpeg", "-v", "error", "-y", "-i", src, "-ac", "2", "-ar", "44100", "in44.wav"], check=True)
        subprocess.run([sys.executable, "-m", "demucs", "--two-stems=vocals", "-n", "htdemucs", "-o", "sep", "in44.wav"], check=True)
        subprocess.run(["ffmpeg", "-v", "error", "-y", "-i", "sep/htdemucs/in44/vocals.wav", "-ac", "1", "-ar", "16000", "vocals.wav"], check=True)
        subprocess.run(["ffmpeg", "-v", "error", "-y", "-i", "sep/htdemucs/in44/vocals.wav", "-c:a", "aac", "-b:a", "128k", f"{out}/vocals.m4a"], check=True)
        audio = "vocals.wav"
    except Exception as e:
        print("separation failed:", e)
from faster_whisper import WhisperModel
import soundfile as sf, numpy as np
def load(a):
    x, sr = sf.read(a, dtype='float32')
    return x if x.ndim == 1 else x.mean(1)
m = WhisperModel(model_name, device="cpu", compute_type="int8")
res = {}
for name, a in (("vocals", audio), ("mix", "mix.wav")) if audio != "mix.wav" else (("mix", "mix.wav"),):
    segs, info = m.transcribe(load(a), language=lang, word_timestamps=True, beam_size=5,
                              condition_on_previous_text=False, temperature=0)
    lines, words = [], []
    for s in segs:
        lines.append({"start": round(s.start, 2), "end": round(s.end, 2), "text": s.text.strip()})
        for w in s.words or []:
            words.append({"start": round(w.start, 2), "end": round(w.end, 2), "word": w.word.strip(), "p": round(w.probability, 2)})
    res[name] = {"lines": lines, "words": words}
    with open(f"{out}/text_{name}.txt", "w") as f:
        for l in lines: f.write(f"[{l['start']:6.2f} - {l['end']:6.2f}] {l['text']}\n")
    print("==", name); print(open(f"{out}/text_{name}.txt").read())
json.dump(res, open(f"{out}/result.json", "w"), ensure_ascii=False, indent=1)
