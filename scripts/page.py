"""The presentation page, docs/index.html and docs/es/index.html: both languages from the same skeleton, so that neither falls behind.
Without arguments it writes them; `--check` says whether they are what this makes, and whether every file they ask for is there."""
import pathlib, re, sys
OUT = pathlib.Path(__file__).resolve().parent.parent / "docs"
DMG = "https://github.com/cedarcreeks/Fujilink/releases/latest/download/Fujilink.dmg"
REPO = "https://github.com/cedarcreeks/Fujilink"
T = {
"en": dict(lang="en", other="es/", other_name="Español", root="",
  title="Fujilink: your Fujifilm's photos on your Mac, by Wi-Fi",
  description="A free Mac app that copies photos from a Fujifilm X or GFX camera over the camera's own Wi-Fi. It only reads: it cannot delete or change anything on the camera.",
  h1="Your Fujifilm's photos, on your Mac, without the phone in between",
  lead="Fujilink uses the camera's own Wi-Fi, shows you what is on the card and copies what you choose, at full size. It is free and open source.",
  get="Download for Mac", need="macOS 13 or later, Apple Silicon or Intel. Less than 1 MB.",
  alt="Fujilink's window: the photos on the card in rows, five of them chosen, and the buttons Copy new and Copy 5",
  how="How it goes", steps=[
    ("On the camera", "With a photo on the screen, press MENU/OK and choose <b>WIRELESS COMMUNICATION</b>."),
    ("On the Mac", "In the Wi-Fi menu, choose the network that starts with <b>FUJIFILM</b>."),
    ("In Fujilink", "Press <b>Connect</b>, and OK on the camera if it asks. The newest photos come first; <b>Copy new</b> brings what is not on the Mac yet.")],
  safe="It only reads", safe_p="Fujilink cannot delete, rename or format, nor change a setting, a recipe or the clock. What it can say to the camera is a short closed list, and a second list checks every message before it leaves.",
  safe_a="How that is guaranteed",
  priv="Nothing leaves your Mac", priv_p="No account, no internet, no statistics. It runs inside macOS's sandbox and only writes in the folder you choose.",
  fast="Whole files", fast_p="JPEG and films arrive as they are on the card and are checked before they get their name. Around 2.7 MB per second with an X-T30 II, which is as fast as its Wi-Fi goes.",
  open_h="The first time you open it", open_p="macOS will say that it could not check Fujilink. That is because registering an app with Apple costs 99 dollars a year, and this one is free. To open it:",
  open_s=["Click <b>Done</b> in that message.", "Open <b>System Settings → Privacy &amp; Security</b> and scroll down to the line about Fujilink.", "Click <b>Open Anyway</b>. It only happens once."],
  cams="Cameras tried", head=["Camera", "JPEG", "RAF by Wi-Fi", "Film"], row=["X-T30 II", "Yes, whole", "No, the camera refuses", "Yes, whole"],
  cams_p="Only one so far, the author's. Others with WIRELESS COMMUNICATION in the playback menu speak the same language and should work. The X100VI, X-T30 III and other recent ones hide their Wi-Fi, and Fujilink cannot reach them yet.",
  tell="Did you try yours? Say how it went",
  next_h="In the next version, being tested now", next_l=["Copying by cable or from the card, with RAF files", "RAF files by Wi-Fi with the cameras that have PC AUTO SAVE", "Recent cameras that pair by Bluetooth", "Going on by itself when the camera falls asleep", "Adding to each photo the place where you took it, from a GPS track"],
  foot="Made by cedarcreeks with the help of an AI, under the MIT licence. Fujilink is not made, endorsed or supported by FUJIFILM Corporation. The photos in the picture are drawings.",
  code="Code", issues="Problems and questions"),
"es": dict(lang="es", other="../", other_name="English", root="../",
  title="Fujilink: las fotos de tu Fujifilm en el Mac, por wifi",
  description="App gratuita para Mac que copia las fotos de una cámara Fujifilm X o GFX por el wifi de la propia cámara. Sólo lee: no puede borrar ni cambiar nada en la cámara.",
  h1="Las fotos de tu Fujifilm en el Mac, sin pasar por el móvil",
  lead="Fujilink usa el wifi de la propia cámara, te enseña lo que hay en la tarjeta y copia lo que elijas, a tamaño completo. Es gratis y de código abierto.",
  get="Descargar para Mac", need="macOS 13 o posterior, Apple Silicon o Intel. Menos de 1 MB.",
  alt="La ventana de Fujilink: las fotos de la tarjeta en filas, cinco elegidas, y los botones para copiar",
  how="Cómo se usa", steps=[
    ("En la cámara", "Con una foto en la pantalla, pulsa MENU/OK y elige la <b>comunicación inalámbrica</b> (WIRELESS COMMUNICATION)."),
    ("En el Mac", "En el menú de wifi, elige la red que empieza por <b>FUJIFILM</b>."),
    ("En Fujilink", "Pulsa <b>Conectar</b>, y OK en la cámara si lo pide. Las fotos más nuevas salen primero; <b>Copiar lo nuevo</b> trae lo que aún no está en el Mac.")],
  safe="Sólo lee", safe_p="Fujilink no puede borrar, cambiar nombres ni formatear, ni tocar un ajuste, una receta o el reloj. Lo que puede decirle a la cámara es una lista corta y cerrada, y una segunda lista revisa cada mensaje antes de que salga.",
  safe_a="Cómo se garantiza (en inglés)",
  priv="Nada sale de tu Mac", priv_p="Sin cuenta, sin internet y sin estadísticas. Funciona dentro del recinto de seguridad de macOS y sólo escribe en la carpeta que elijas.",
  fast="Ficheros enteros", fast_p="Los JPEG y los vídeos llegan como están en la tarjeta y se comprueban antes de darles nombre. Unos 2,7 MB por segundo con una X-T30 II, que es lo que da su wifi.",
  open_h="La primera vez que la abras", open_p="macOS dirá que no ha podido comprobar Fujilink. Es porque registrar una app en Apple cuesta 99 dólares al año, y ésta es gratis. Para abrirla:",
  open_s=["Pulsa <b>Aceptar</b> en ese mensaje.", "Abre <b>Ajustes del Sistema → Privacidad y seguridad</b> y baja hasta la línea que habla de Fujilink.", "Pulsa <b>Abrir igualmente</b>. Sólo pasa una vez."],
  cams="Cámaras probadas", head=["Cámara", "JPEG", "RAF por wifi", "Vídeo"], row=["X-T30 II", "Sí, entero", "No, la cámara se niega", "Sí, entero"],
  cams_p="De momento una, la del autor. Otras con comunicación inalámbrica en el menú de reproducción hablan el mismo idioma y deberían funcionar. La X100VI, la X-T30 III y otras recientes esconden su wifi, y Fujilink aún no llega a ellas.",
  tell="¿Has probado la tuya? Cuenta cómo ha ido",
  next_h="En la próxima versión, ahora en pruebas", next_l=["Copiar por cable o desde la tarjeta, con los RAF", "Los RAF por wifi con las cámaras que tienen PC AUTO SAVE", "Las cámaras recientes que se emparejan por Bluetooth", "Seguir sola cuando la cámara se duerme", "Añadir a cada foto el lugar donde la hiciste, desde un recorrido GPS"],
  foot="Hecha por cedarcreeks con ayuda de una IA, con licencia MIT. FUJIFILM Corporation no hace, avala ni mantiene Fujilink. Las fotos de la imagen son dibujos.",
  code="Código", issues="Problemas y preguntas"),
}
CSS = """
:root{--clay:#8d4f2c;--clay-ink:#7a4021;--ink:#221d1a;--soft:#6a5e56;--paper:#fbf7f0;--card:#f2eadd;--line:#e2d6c4;--on-clay:#fff8ee}
@media(prefers-color-scheme:dark){:root{--clay:#b8693d;--clay-ink:#e39b6e;--ink:#f3ebe0;--soft:#b9aa9c;--paper:#1b1715;--card:#26201c;--line:#3a312b;--on-clay:#1b1210}}
*{box-sizing:border-box}
body{margin:0;background:var(--paper);color:var(--ink);font:17px/1.6 system-ui,-apple-system,"Segoe UI",sans-serif}
.wrap{max-width:1000px;margin:0 auto;padding:0 24px}
h1,h2,h3{font-family:ui-rounded,"SF Pro Rounded",system-ui,sans-serif;line-height:1.15;text-wrap:balance;margin:0}
h1{font-size:clamp(2rem,5.4vw,3.3rem);letter-spacing:-.02em;max-width:17em}
h2{font-size:1.6rem}h3{font-size:1.1rem}
p{margin:.5rem 0 0;max-width:62ch}
a{color:var(--clay-ink)}a:focus-visible,.get:focus-visible{outline:3px solid var(--clay);outline-offset:3px}
nav{display:flex;align-items:center;gap:12px;padding:20px 0}nav img{width:44px;height:44px}nav b{font-size:1.15rem;margin-right:auto}
header{padding:32px 0 40px}.lead{font-size:1.2rem;color:var(--soft);margin-top:18px}
.get{display:inline-block;margin-top:26px;padding:13px 26px;border-radius:12px;background:var(--clay);color:var(--on-clay);font-weight:600;text-decoration:none}
.need{font-size:.92rem;color:var(--soft)}
.shot{display:block;width:100%;height:auto;border:1px solid var(--line);border-radius:14px;background:#fff}
section{padding:52px 0 0}
.steps{list-style:none;counter-reset:s;margin:24px 0 0;padding:0;display:grid;grid-template-columns:repeat(auto-fit,minmax(240px,1fr));gap:28px}
.steps li{counter-increment:s;border-top:3px solid var(--clay);padding-top:14px}
.steps h3::before{content:counter(s) ". "}
.three{display:grid;grid-template-columns:repeat(auto-fit,minmax(260px,1fr));gap:36px}
.panel{background:var(--card);border-radius:16px;padding:28px}
.scroll{overflow-x:auto}table{border-collapse:collapse;margin-top:18px;min-width:520px}
th,td{text-align:left;padding:10px 26px 10px 0;border-bottom:1px solid var(--line)}th{font-size:.9rem;color:var(--soft);font-weight:600}
ol.plain,ul.plain{padding-left:1.3em;margin:.7rem 0 0}.plain li{margin:.35rem 0}
footer{margin-top:64px;border-top:1px solid var(--line);padding:24px 0 48px;color:var(--soft);font-size:.92rem}
"""
def page(t):
    r = t["root"]
    steps = "".join(f"<li><h3>{a}</h3><p>{b}</p></li>" for a, b in t["steps"])
    li = lambda xs: "".join(f"<li>{x}</li>" for x in xs)
    return f"""<!DOCTYPE html>
<html lang="{t['lang']}">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width,initial-scale=1">
<title>{t['title']}</title>
<meta name="description" content="{t['description']}">
<meta property="og:title" content="{t['title']}"><meta property="og:description" content="{t['description']}">
<meta property="og:type" content="website"><meta property="og:image" content="https://cedarcreeks.github.io/Fujilink/img/window.png">
<link rel="alternate" hreflang="en" href="https://cedarcreeks.github.io/Fujilink/"><link rel="alternate" hreflang="es" href="https://cedarcreeks.github.io/Fujilink/es/">
<link rel="icon" href="{r}img/icon.png">
<style>{CSS}</style>
</head>
<body><div class="wrap">
<nav><img src="{r}img/icon.png" alt=""><b>Fujilink</b><a href="{t['other']}" hreflang="{'es' if t['lang']=='en' else 'en'}">{t['other_name']}</a><a href="{REPO}">GitHub</a></nav>
<header>
<h1>{t['h1']}</h1>
<p class="lead">{t['lead']}</p>
<a class="get" href="{DMG}">{t['get']}</a>
<p class="need">{t['need']}</p>
</header>
<main>
<img class="shot" src="{r}img/window.png" width="1440" height="876" alt="{t['alt']}">
<section><h2>{t['how']}</h2><ol class="steps">{steps}</ol></section>
<section class="three">
<div><h2>{t['safe']}</h2><p>{t['safe_p']}</p><p><a href="{REPO}/blob/main/SECURITY.md">{t['safe_a']}</a></p></div>
<div><h2>{t['priv']}</h2><p>{t['priv_p']}</p></div>
<div><h2>{t['fast']}</h2><p>{t['fast_p']}</p></div>
</section>
<section><div class="panel"><h2>{t['open_h']}</h2><p>{t['open_p']}</p><ol class="plain">{li(t['open_s'])}</ol></div></section>
<section><h2>{t['cams']}</h2>
<div class="scroll"><table><thead><tr>{''.join(f'<th scope="col">{x}</th>' for x in t['head'])}</tr></thead><tbody><tr>{''.join(f'<td>{x}</td>' for x in t['row'])}</tr></tbody></table></div>
<p>{t['cams_p']}</p><p><a href="{REPO}/issues/new?template=camera.yml">{t['tell']}</a></p></section>
<section><h2>{t['next_h']}</h2><ul class="plain">{li(t['next_l'])}</ul></section>
</main>
<footer><p>{t['foot']}</p><p><a href="{REPO}">{t['code']}</a> · <a href="{REPO}/issues">{t['issues']}</a></p></footer>
</div></body></html>
"""
PAGES = {OUT / "index.html": page(T["en"]), OUT / "es/index.html": page(T["es"])}
assert T["en"].keys() == T["es"].keys() and all(len(T["en"][k]) == len(T["es"][k]) for k in ("steps", "next_l", "open_s", "head", "row"))
if sys.argv[1:] == ["--check"]:
    bad = [f"{f.relative_to(OUT.parent)}: not what scripts/page.py makes" for f, s in PAGES.items() if not f.is_file() or f.read_text() != s]
    for f, s in PAGES.items():
        here = [x for x in re.findall(r'(?:href|src)="([^"]+)"', s) if not x.startswith("https://")]
        bad += [f"{f.relative_to(OUT.parent)}: there is no {x}" for x in here if not (f.parent / x / ("index.html" if x.endswith("/") else "")).is_file()]
    print("\n".join(bad) or f"page: {len(PAGES)} languages")
    sys.exit(bool(bad))
for f, s in PAGES.items():
    f.parent.mkdir(parents=True, exist_ok=True)
    f.write_text(s)
