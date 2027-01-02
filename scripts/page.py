"""The presentation page, docs/index.html and docs/es/index.html: both languages from the same skeleton, so that neither falls behind.
Without arguments it writes them; `--check` says whether they are what this makes, and whether every file they ask for is there."""
import pathlib, re, sys
OUT = pathlib.Path(__file__).resolve().parent.parent / "docs"
DMG = "https://github.com/cedarcreeks/Fujilink/releases/latest/download/Fujilink.dmg"
REPO = "https://github.com/cedarcreeks/Fujilink"
# The speeds are those of docs/PROTOCOL.md: an X-T30 II, December 2026. Anything worked out from them says so on the page.
WIFI, CABLE, PHOTO, EACH = 2.7, (21, 25), 17, 8.0          # MB/s, MB/s, the MB of a photo, its seconds by Wi-Fi
T = {
"en": dict(lang="en", other="es/", other_name="Español", root="",
  title="Fujilink: your Fujifilm's photos on your Mac, by Wi-Fi or cable",
  description="A free Mac app that copies photos from a Fujifilm X or GFX camera: over the camera's own Wi-Fi, by cable, or from its card. It only reads: it cannot delete or change your photos or settings.",
  nav=["What it does", "Speed", "Works with"],
  h1="Your Fujifilm's photos, on your Mac, without the phone in between",
  lead="Over the camera's own Wi-Fi, by cable, or from its card. See what is there, choose, and copy it at full size. Free and open source.",
  get="Download for Mac", need="macOS 13 or later, Apple Silicon or Intel. Less than 2 MB.",
  alt="Twenty seconds of Fujilink: it connects to the camera, five photos are chosen and it copies them",
  facts=[("2.7 MB/s", "by the camera's Wi-Fi: a full-size photo in 8 seconds"), ("21–25 MB/s", "by cable, RAF files and films too"),
         ("0.8 s", "to list 1,268 files by cable, once the Mac knows the camera"), ("0", "things written, changed or deleted on the card")],
  how="By Wi-Fi, in three steps", steps=[
    ("On the camera", "With a photo on the screen, press MENU/OK and choose <b>WIRELESS COMMUNICATION</b>."),
    ("On the Mac", "In the Wi-Fi menu, choose the network that starts with <b>FUJIFILM</b>."),
    ("In Fujilink", "Press <b>Connect</b>, and OK on the camera if it asks.")],
  does_h="What it does", does=[
    ("choosing", "See the card, and choose", "Every photo with its miniature, the newest first and the upright ones upright. Mark the ones you want, or press <b>Copy new</b>: it brings only what is not on the Mac yet, even if the rest came another way.",
     "Fujilink's window with the photos on an X-T30 II, five of them chosen"),
    ("card", "RAF files and films, by cable or from the card", "Connect the camera as <b>USB CARD READER</b>, or put its card in the Mac. RAF files have their miniature, films say how long they last, and three boxes show or hide each kind.",
     "The same window by cable: every photo beside its RAF, three RAF files chosen, and two films with their length"),
    ("waiting", "The camera falls asleep? The copy waits", "When it is back, Fujilink goes on by itself where it was, even in the middle of a photo. What you had chosen is still chosen, and nothing is copied twice.",
     "Six photos already copied, and a line that says that the camera has gone and that Fujilink goes on by itself")],
  places=("Where you took them", "Choose the GPX track of your phone or watch with <b>Add places…</b>, and each copied photo gets the place where you were when you took it: inside a JPEG, and in an <code>.xmp</code> beside a RAF. The camera is not touched.",
     "A track on a map with four photos, each at the point where it was taken"),
  term=("Also from the terminal", "The same, without a window, for your own scripts. It is built from <a href=\"{repo}#from-the-terminal\">the code</a> with one command."),
  fast_h="How fast it is", fast_p="Measured with an X-T30 II and a Mac with an M5, in December 2026.",
  copy_n="By cable it is eight or nine times as fast. The lighter end of the bar is what changed from one file to another.", copy_h="Copying", copy_u="MB per second; longer is better", list_h="Listing 1,268 files by cable", list_u="seconds; shorter is better",
  cable="By cable", wifi="By Wi-Fi", usual="macOS's usual way", ours="The way Fujilink asks",
  tips=["Photos, films and a RAF came at 21 to 25 MB/s", "Nine copies, 152 pieces of 1 MiB: the radio gives 2.7 MB/s and no more", "macOS reads the first half megabyte of every photo before telling of it", "Fujilink asks for the names first, and for each miniature when it is seen"],
  list_n="The first time after plugging it in, the camera itself takes some 33 seconds more to tell the Mac of its files.",
  where_h="Where the 8 seconds of a 17 MB photo go, by Wi-Fi", where=["The camera's radio", "Asking for its details", "Waiting for the first piece", "Between one piece and the next"],
  where_n="Four fifths are the camera's radio, and no program can hurry it. Fujilink has trimmed the rest.",
  calc_h="How long will yours take?", calc_l="photos of 17 MB", calc_n="Worked out from the speeds above.", mins=["min", "s"], upto="up to ",
  table="The figures, in a table", table_head=["What", "How much", "How it was measured"],
  table_rows=[("Copying by Wi-Fi", "2.7 MB/s", "Nine copies, 152 pieces of 1 MiB"), ("A 17 MB photo by Wi-Fi", "8.0 s", "6.4 radio, 0.65 details, 0.65 first piece, 0.27 between pieces"),
    ("Copying by cable", "21 to 25 MB/s", "Photos, films and a RAF"), ("Listing 1,268 files by cable", "28 s, and 0.8 s", "macOS's usual way, and the way Fujilink asks"), ("The first list by Wi-Fi", "111 s", "873 files. The next time the list is there at once, because the Mac remembers it")],
  table_a="How it was measured, step by step",
  works_h="What it works with",
  ways_h="Your camera", ways_head=["", "JPEG", "Films", "RAF"], yes="Yes", no="No", wait="Written, not tried",
  ways=[("The camera's Wi-Fi", "X-T30 II", ["yes", "yes", "no"], "The X-T30 II refuses to give its RAF files over Wi-Fi. If yours does give them, Fujilink lists and copies them."),
        ("USB cable", "X-T30 II, as USB CARD READER", ["yes", "yes", "yes"], ""),
        ("The card in the Mac", "With a test card that macOS mounts", ["yes", "yes", "yes"], ""),
        ("PC AUTO SAVE", "Cameras up to 2022, on your home Wi-Fi", ["wait", "wait", "wait"], "")],
  cams=[("Tried", "X-T30 II", "Two months ago nobody had: it is the author's."), ("Should work", "Other X and GFX cameras", "Those with WIRELESS COMMUNICATION in the playback menu speak the same language."),
        ("Waiting for someone", "X100VI, X-T30 III and other recent ones", "They hide their Wi-Fi until something pairs with them by Bluetooth. Fujilink knows how, but nobody has tried it on a real one.")],
  tell="Did you try yours? Say how it went",
  apps_h="Your programs", apps_p="A copy is the camera's own file: same name, same bytes, checked before it gets its name. What opens your photos from the card opens them from here.",
  apps_head=["Opened with copies made by Fujilink", "JPEG", "RAF", "Films"],
  apps=[("Finder and Quick Look", "macOS 27", ["yes", "yes", "yes"]), ("CedarLabs", "Has Fujilink inside, as its first tab", ["yes", "yes", ""]), ("DaVinci Resolve 19", "", ["", "", "yes"]), ("VLC", "", ["", "", "yes"])],
  apps_n="Lightroom, Photoshop, Capture One or darktable get the same files that they would read from the card; they are not on the author's Mac, so nobody has ticked them here. The <code>.xmp</code> with the place of a RAF is of the kind that Lightroom reads, and that is not tried either.",
  mac_h="Your Mac", macs=[("macOS 13 or later", "Made on macOS 27"), ("Apple Silicon", "Where the speeds above were measured"), ("Intel", "Every change is tested on an Intel Mac with macOS 15"), ("English and Spanish", "You choose in the window")],
  only_h="It only reads", only_p="What Fujilink can say to a camera is a closed list of twelve orders, and a second list, written apart, checks every message before it leaves.",
  can_h="What it can say", can=["Hello, and goodbye", "What files are there?", "What is this one like?", "Its miniature, please", "The file, piece by piece", "How this session answers"],
  cannot_h="What it has no words for", cannot=["Delete", "Format", "Rename", "Upload", "Take a photo", "Settings and recipes", "The clock", "The firmware"],
  only_n="The one thing it can leave on a camera is its name among the paired devices, if you ask it to pair by Bluetooth.",
  only_a="How that is guaranteed", priv="And nothing leaves your Mac: no account, no internet, no statistics. It runs inside macOS's sandbox and writes only in Pictures, in the folder you choose, in its log and in its cache.",
  open_h="The first time you open it", open_p="macOS will say that it could not check Fujilink. That is because registering an app with Apple costs 99 dollars a year, and this one is free. To open it:",
  open_s=["Click <b>Done</b> in that message.", "Open <b>System Settings → Privacy &amp; Security</b> and scroll down to the line about Fujilink.", "Click <b>Open Anyway</b>. It only happens once."],
  foot="Made by cedarcreeks with the help of an AI, under the MIT licence. Fujilink is not made, endorsed or supported by FUJIFILM Corporation.",
  photos="The pictures are the real window, with a simulated camera. Its photos are free ones (CC0) from StockSnap, by Bonnie Moreland, Leeroy, Samuel Zeller and Negative Space.",
  code="Code", issues="Problems and questions"),
"es": dict(lang="es", other="../", other_name="English", root="../",
  title="Fujilink: las fotos de tu Fujifilm en el Mac, por wifi o por cable",
  description="App gratuita para Mac que copia las fotos de una cámara Fujifilm X o GFX: por el wifi de la propia cámara, por cable o desde la tarjeta. Sólo lee: no puede borrar ni cambiar tus fotos ni tus ajustes.",
  nav=["Qué hace", "Velocidad", "Con qué funciona"],
  h1="Las fotos de tu Fujifilm en el Mac, sin pasar por el móvil",
  lead="Por el wifi de la propia cámara, por cable o desde la tarjeta. Mira lo que hay, elige y cópialo a tamaño completo. Gratis y de código abierto.",
  get="Descargar para Mac", need="macOS 13 o posterior, Apple Silicon o Intel. Menos de 2 MB.",
  alt="Veinte segundos de Fujilink: se conecta a la cámara, se eligen cinco fotos y las copia",
  facts=[("2,7 MB/s", "por el wifi de la cámara: una foto entera en 8 segundos"), ("21–25 MB/s", "por cable, también los RAF y los vídeos"),
         ("0,8 s", "en listar 1.268 ficheros por cable, cuando el Mac ya conoce la cámara"), ("0", "cosas escritas, cambiadas o borradas en la tarjeta")],
  how="Por wifi, en tres pasos", steps=[
    ("En la cámara", "Con una foto en la pantalla, pulsa MENU/OK y elige la <b>comunicación inalámbrica</b> (WIRELESS COMMUNICATION)."),
    ("En el Mac", "En el menú de wifi, elige la red que empieza por <b>FUJIFILM</b>."),
    ("En Fujilink", "Pulsa <b>Conectar</b>, y OK en la cámara si lo pide.")],
  does_h="Qué hace", does=[
    ("choosing", "Mira la tarjeta y elige", "Cada foto con su miniatura, las más nuevas primero y las verticales en vertical. Marca las que quieras o pulsa <b>Copiar lo nuevo</b>: trae sólo lo que aún no está en el Mac, aunque lo demás viniera por otro camino.",
     "La ventana de Fujilink con las fotos de una X-T30 II, cinco de ellas elegidas"),
    ("card", "Los RAF y los vídeos, por cable o desde la tarjeta", "Conecta la cámara como <b>USB CARD READER</b>, o mete su tarjeta en el Mac. Los RAF tienen su miniatura, los vídeos dicen cuánto duran y tres casillas enseñan o esconden cada tipo.",
     "La misma ventana por cable: cada foto junto a su RAF, tres RAF elegidos y dos vídeos con su duración"),
    ("waiting", "¿Se duerme la cámara? La copia espera", "Cuando vuelve, Fujilink sigue solo por donde iba, aunque fuera a mitad de una foto. Lo que habías elegido sigue elegido, y nada se copia dos veces.",
     "Seis fotos ya copiadas y una línea que dice que la cámara se ha ido y que Fujilink sigue solo")],
  places=("Dónde las hiciste", "Elige con <b>Añadir lugares…</b> el recorrido GPX del móvil o del reloj, y cada foto copiada recibe el sitio donde estabas al hacerla: dentro del JPEG, y en un <code>.xmp</code> junto al RAF. La cámara no se toca.",
     "Un recorrido en un mapa con cuatro fotos, cada una en el punto donde se hizo"),
  term=("También desde el terminal", "Lo mismo, sin ventana, para tus propios guiones. Se construye desde <a href=\"{repo}#from-the-terminal\">el código</a> (en inglés) con una orden."),
  fast_h="Cómo es de rápida", fast_p="Medido con una X-T30 II y un Mac con un M5, en diciembre de 2026.",
  copy_n="Por cable es ocho o nueve veces más rápido. La punta clara de la barra es lo que varió de un fichero a otro.", copy_h="Copiar", copy_u="MB por segundo; más largo, mejor", list_h="Listar 1.268 ficheros por cable", list_u="segundos; más corto, mejor",
  cable="Por cable", wifi="Por wifi", usual="Como lo hace macOS", ours="Como lo pide Fujilink",
  tips=["Fotos, vídeos y un RAF llegaron a entre 21 y 25 MB/s", "Nueve copias, 152 trozos de 1 MiB: la radio da 2,7 MB/s y no más", "macOS lee el primer medio megabyte de cada foto antes de hablar de ella", "Fujilink pide primero los nombres, y cada miniatura cuando se va a ver"],
  list_n="La primera vez después de enchufarla, la propia cámara tarda unos 33 segundos más en decirle al Mac qué ficheros tiene.",
  where_h="En qué se van los 8 segundos de una foto de 17 MB, por wifi", where=["La radio de la cámara", "Preguntar cómo es", "Esperar el primer trozo", "Entre un trozo y el siguiente"],
  where_n="Cuatro quintas partes son la radio de la cámara, y ningún programa puede darle prisa. Lo demás ya lo ha recortado Fujilink.",
  calc_h="¿Cuánto tardarán las tuyas?", calc_l="fotos de 17 MB", calc_n="Calculado con las velocidades de arriba.", mins=["min", "s"], upto="hasta ",
  table="Las cifras, en una tabla", table_head=["Qué", "Cuánto", "Cómo se midió"],
  table_rows=[("Copiar por wifi", "2,7 MB/s", "Nueve copias, 152 trozos de 1 MiB"), ("Una foto de 17 MB por wifi", "8,0 s", "6,4 de radio, 0,65 de detalles, 0,65 del primer trozo y 0,27 entre trozos"),
    ("Copiar por cable", "de 21 a 25 MB/s", "Fotos, vídeos y un RAF"), ("Listar 1.268 ficheros por cable", "28 s y 0,8 s", "Como lo hace macOS y como lo pide Fujilink"), ("La primera lista por wifi", "111 s", "873 ficheros. La vez siguiente la lista sale al momento, porque el Mac la recuerda")],
  table_a="Cómo se midió, paso a paso (en inglés)",
  works_h="Con qué funciona",
  ways_h="Tu cámara", ways_head=["", "JPEG", "Vídeos", "RAF"], yes="Sí", no="No", wait="Escrito, sin probar",
  ways=[("El wifi de la cámara", "X-T30 II", ["yes", "yes", "no"], "La X-T30 II se niega a dar sus RAF por wifi. Si la tuya los da, Fujilink los enseña y los copia."),
        ("Cable USB", "X-T30 II, como USB CARD READER", ["yes", "yes", "yes"], ""),
        ("La tarjeta en el Mac", "Con una tarjeta de prueba que monta macOS", ["yes", "yes", "yes"], ""),
        ("PC AUTO SAVE", "Cámaras de hasta 2022, en el wifi de casa", ["wait", "wait", "wait"], "")],
  cams=[("Probada", "X-T30 II", "De momento una: la del autor."), ("Deberían funcionar", "Otras cámaras X y GFX", "Las que tienen comunicación inalámbrica en el menú de reproducción hablan el mismo idioma."),
        ("A la espera de alguien", "X100VI, X-T30 III y otras recientes", "Esconden su wifi hasta que algo se empareja con ellas por Bluetooth. Fujilink sabe hacerlo, pero nadie lo ha probado con una de verdad.")],
  tell="¿Has probado la tuya? Cuenta cómo ha ido",
  apps_h="Tus programas", apps_p="Una copia es el propio fichero de la cámara: el mismo nombre, los mismos bytes, y comprobada antes de darle nombre. Lo que abre tus fotos desde la tarjeta las abre desde aquí.",
  apps_head=["Abierto con copias hechas por Fujilink", "JPEG", "RAF", "Vídeos"],
  apps=[("Finder y vista rápida", "macOS 27", ["yes", "yes", "yes"]), ("CedarLabs", "Lleva Fujilink dentro, en su primera pestaña", ["yes", "yes", ""]), ("DaVinci Resolve 19", "", ["", "", "yes"]), ("VLC", "", ["", "", "yes"])],
  apps_n="Lightroom, Photoshop, Capture One o darktable reciben los mismos ficheros que leerían de la tarjeta; no están en el Mac del autor, y por eso aquí nadie los ha marcado. El <code>.xmp</code> con el sitio de un RAF es del tipo que lee Lightroom, y eso tampoco está probado.",
  mac_h="Tu Mac", macs=[("macOS 13 o posterior", "Hecha en macOS 27"), ("Apple Silicon", "Donde se midieron las velocidades de arriba"), ("Intel", "Cada cambio se prueba en un Mac Intel con macOS 15"), ("Español e inglés", "Se elige en la ventana")],
  only_h="Sólo lee", only_p="Lo que Fujilink puede decirle a una cámara es una lista cerrada de doce órdenes, y una segunda lista, escrita aparte, revisa cada mensaje antes de que salga.",
  can_h="Lo que sabe decir", can=["Hola, y adiós", "¿Qué ficheros hay?", "¿Cómo es éste?", "Su miniatura, por favor", "El fichero, trozo a trozo", "Cómo contesta en esta sesión"],
  cannot_h="Para lo que no tiene palabras", cannot=["Borrar", "Formatear", "Cambiar nombres", "Subir ficheros", "Hacer una foto", "Ajustes y recetas", "El reloj", "El firmware"],
  only_n="Lo único que puede dejar en una cámara es su nombre entre los aparatos emparejados, si le pides que se empareje por Bluetooth.",
  only_a="Cómo se garantiza (en inglés)", priv="Y nada sale de tu Mac: sin cuenta, sin internet y sin estadísticas. Funciona dentro del recinto de seguridad de macOS y sólo escribe en Imágenes, en la carpeta que elijas, en su registro y en su caché.",
  open_h="La primera vez que la abras", open_p="macOS dirá que no ha podido comprobar Fujilink. Es porque registrar una app en Apple cuesta 99 dólares al año, y ésta es gratis. Para abrirla:",
  open_s=["Pulsa <b>Aceptar</b> en ese mensaje.", "Abre <b>Ajustes del Sistema → Privacidad y seguridad</b> y baja hasta la línea que habla de Fujilink.", "Pulsa <b>Abrir igualmente</b>. Sólo pasa una vez."],
  foot="Hecha por cedarcreeks con ayuda de una IA, con licencia MIT. FUJIFILM Corporation no hace, avala ni mantiene Fujilink.",
  photos="Las imágenes son la ventana de verdad, con una cámara simulada. Sus fotos son libres (CC0), de StockSnap: de Bonnie Moreland, Leeroy, Samuel Zeller y Negative Space.",
  code="Código", issues="Problemas y preguntas"),
}
T["en"]["cams"][0] = ("Tried", "X-T30 II", "Only one so far: the author's.")
CSS = """
:root{color-scheme:light dark;--clay:#8d4f2c;--clay-ink:#7a4021;--ink:#221d1a;--soft:#6a5e56;--paper:#fbf7f0;--card:#f2eadd;--line:#e2d6c4;--cable:#b5602f;--wifi:#0b7fa6;--rest:#a8937c;--track:#e5d9c6;--good:#246a42;--shade:#3a1f0f22}
@media(prefers-color-scheme:dark){:root{--clay:#b8693d;--clay-ink:#e39b6e;--ink:#f3ebe0;--soft:#b9aa9c;--paper:#1b1715;--card:#26201c;--line:#3a312b;--cable:#c9743f;--wifi:#2f97bd;--rest:#85735f;--track:#39302a;--good:#6fbf8f;--shade:#0006}}
*{box-sizing:border-box}html{scroll-behavior:smooth}
body{margin:0;background:var(--paper);color:var(--ink);font:17px/1.6 system-ui,-apple-system,"Segoe UI",sans-serif}
.wrap{max-width:1120px;margin:0 auto;padding:0 24px}
h1,h2,h3,.facts b,.num{font-family:ui-rounded,"SF Pro Rounded",system-ui,sans-serif;line-height:1.15;text-wrap:balance;margin:0}
h1{font-size:clamp(2.1rem,5.6vw,3.7rem);letter-spacing:-.02em;max-width:15em}
h2{font-size:clamp(1.6rem,3.4vw,2.2rem);letter-spacing:-.01em}h3{font-size:1.25rem}
p{margin:.6rem 0 0;max-width:62ch}.small{font-size:.92rem;color:var(--soft)}code{font-size:.92em}
a{color:var(--clay-ink)}a:focus-visible,summary:focus-visible,input:focus-visible,.bar:focus-visible,video:focus-visible{outline:3px solid var(--wifi);outline-offset:3px;border-radius:4px}
.hero{background:linear-gradient(135deg,#995c36,#54301a);color:#fff8ee;padding-bottom:clamp(120px,24vw,300px)}
.hero a{color:#fff8ee}
nav{display:flex;flex-wrap:wrap;align-items:center;gap:8px 20px;padding:20px 0}nav img{width:44px;height:44px}nav b{font-size:1.15rem;margin-right:auto}nav a{text-decoration:none}nav a:hover{text-decoration:underline}
.hero .lead{font-size:1.22rem;margin-top:18px;color:#f4e3d2}.hero .need{font-size:.95rem;color:#f0d9c4}
.top{display:flex;gap:40px;align-items:center;justify-content:space-between;padding-top:22px}.fish{width:clamp(210px,27vw,310px);height:auto;filter:drop-shadow(0 18px 30px #0006)}
.get{display:inline-block;margin-top:26px;padding:14px 28px;border-radius:12px;font-weight:650;text-decoration:none}
.hero .get{background:#fff8ee;color:#5c3219}.hero a:focus-visible{outline-color:#fff8ee}
.film{margin-top:calc(-1*clamp(88px,20vw,260px))}
.shot{display:block;width:100%;height:auto;border-radius:14px;box-shadow:0 1px 0 var(--line),0 18px 50px -12px var(--shade),0 0 0 1px var(--line)}
section{padding:72px 0 0}
.facts{display:grid;grid-template-columns:repeat(auto-fit,minmax(min(200px,42%),1fr));gap:28px 20px;margin:44px 0 0;padding:0;list-style:none}
.facts b{display:block;font-size:clamp(1.55rem,5vw,2.1rem);color:var(--clay-ink);font-weight:700}.facts span{display:block;margin-top:6px;color:var(--soft);max-width:24ch}
.steps{list-style:none;counter-reset:s;margin:24px 0 0;padding:0;display:grid;grid-template-columns:repeat(auto-fit,minmax(240px,1fr));gap:28px}
.steps li{counter-increment:s;border-top:3px solid var(--clay);padding-top:14px}.steps h3{font-size:1.1rem}.steps h3::before{content:counter(s) ". "}
.does{display:grid;grid-template-columns:1.75fr 1fr;gap:20px 44px;align-items:center;margin-top:40px}.does>div{min-width:0}.does+.does{margin-top:64px}
.does:nth-of-type(even)>div:first-child{order:2}.does:nth-of-type(even){grid-template-columns:1fr 1.75fr}
.grid{display:grid;grid-template-columns:repeat(auto-fit,minmax(min(100%,400px),1fr));gap:20px;margin-top:28px}
.panel{background:var(--card);border-radius:16px;padding:26px 28px;min-width:0}.wide{grid-column:1/-1}
.panel h3+.small{margin-top:4px}
.bar{display:grid;grid-template-columns:minmax(6.2em,auto) 1fr 4.2em;gap:12px;align-items:center;margin-top:14px;position:relative}
.bar span{line-height:1.25}.bar u{display:block;height:20px;border-left:1px solid var(--soft)}.bar i{display:block;height:20px;border-radius:0 4px 4px 0;min-width:3px}.num{font-variant-numeric:tabular-nums;font-weight:650}
.list .bar{grid-template-columns:9.6em 1fr 3em}
[data-tip]:hover::after,[data-tip]:focus-visible::after{content:attr(data-tip);position:absolute;left:0;bottom:calc(100% + 6px);background:var(--ink);color:var(--paper);font-size:.88rem;line-height:1.35;padding:7px 11px;border-radius:8px;max-width:min(100%,36ch);z-index:2;pointer-events:none}
.stack{display:flex;gap:2px;height:30px;margin:18px 0 0}.stack i{display:block;min-width:2px;background:var(--rest)}.stack i:first-child{background:var(--wifi)}.stack i:last-child{border-radius:0 4px 4px 0}
.key{list-style:none;margin:16px 0 0;padding:0;display:grid;grid-template-columns:repeat(auto-fit,minmax(210px,1fr));gap:10px 24px}.key li{padding-left:20px;position:relative;line-height:1.35}
.key li::before{content:"";position:absolute;left:0;top:.28em;width:11px;height:11px;border-radius:3px;background:var(--rest)}.key li:first-child::before{background:var(--wifi)}.key .num{display:block;font-size:1.15rem}
input[type=range]{width:100%;margin:14px 0 4px;accent-color:var(--clay);height:28px}.calc output{font-size:1.5rem}.calc .bar{grid-template-columns:minmax(6.2em,auto) 1fr 9.6em}
details{margin-top:20px}summary{cursor:pointer;color:var(--clay-ink);padding:6px 0}
.scroll{overflow-x:auto}table{border-collapse:collapse;margin-top:12px;width:100%}.figures{min-width:560px}
th,td{text-align:left;padding:11px 18px 11px 0;border-bottom:1px solid var(--line);vertical-align:top}thead th{font-size:.9rem;color:var(--soft);font-weight:600}tbody th{font-weight:600}tbody th span{display:block;font-weight:400;font-size:.9rem;color:var(--soft)}
.marks td{width:17%;line-height:1.3}.mark{display:flex;gap:7px;align-items:baseline}.mark svg{width:15px;height:15px;flex:none;position:relative;top:2px}
.yes{color:var(--good);font-weight:600}.no,.wait,.none{color:var(--soft)}
.cams{display:grid;grid-template-columns:repeat(auto-fit,minmax(240px,1fr));gap:24px;margin:28px 0 0;padding:0;list-style:none}.cams li{border-top:3px solid var(--line);padding-top:12px}.cams li:first-child{border-color:var(--good)}.cams b{display:block;font-size:1.1rem}
.after{margin-top:24px}
.macs{display:grid;grid-template-columns:repeat(auto-fit,minmax(200px,1fr));gap:16px 28px;margin:14px 0 0;padding:0;list-style:none}.macs b{display:block}.macs span{color:var(--soft);font-size:.95rem}
.words{display:flex;flex-wrap:wrap;gap:10px;margin:14px 0 0;padding:0;list-style:none}.words li{padding:7px 14px;border-radius:10px;background:var(--paper);border:1px solid var(--line)}.never li{color:var(--soft);text-decoration:line-through;text-decoration-thickness:1.5px;background:none;border-style:dashed}
pre{margin:0;background:#211a16;color:#f3ebe0;border-radius:14px;padding:22px 24px;overflow-x:auto;font:14px/1.7 ui-monospace,SFMono-Regular,Menlo,monospace}pre b{color:#e39b6e;font-weight:600}pre i{color:#b9aa9c;font-style:normal}
ol.plain{padding-left:1.3em;margin:.7rem 0 0}.plain li{margin:.35rem 0}
.last{text-align:center;padding-top:88px}.last p{margin-inline:auto}.last .get{background:#8d4f2c;color:#fff8ee}
footer{margin-top:72px;border-top:1px solid var(--line);padding:24px 0 48px;color:var(--soft);font-size:.92rem}footer p{max-width:80ch}
@media(max-width:820px){.does,.does:nth-of-type(even){grid-template-columns:1fr}.does:nth-of-type(even)>div:first-child{order:0}section{padding-top:56px}.links,.fish{display:none}.marks td{width:auto}.marks .mark b{font-weight:inherit}.marks th,.marks td{padding-right:10px}}
@media(max-width:520px){.panel{padding:22px 18px}.marks,.marks tbody{display:block}.marks thead{display:none}.marks tr{display:grid;grid-template-columns:repeat(3,1fr);gap:8px;border-bottom:1px solid var(--line);padding:12px 0}.marks tbody th{grid-column:1/-1;padding:0;border:0}.marks tbody td{padding:0;border:0}.marks td::before{content:attr(data-of);display:block;font-size:.85rem;color:var(--soft);font-weight:400}.marks .wait b{font-size:.88rem;line-height:1.25}.bar,.list .bar,.calc .bar{grid-template-columns:1fr auto;gap:5px 12px}.bar span{grid-column:1/-1}}
@media(prefers-reduced-motion:reduce){html{scroll-behavior:auto}}
"""
SVG = {"yes": '<path d="M2 8.5 6 12.5 14 3.5" fill="none" stroke="currentColor" stroke-width="2.4" stroke-linecap="round" stroke-linejoin="round"/>',
       "no": '<path d="M3 3 13 13M13 3 3 13" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round"/>',
       "wait": '<circle cx="8" cy="8" r="6" fill="none" stroke="currentColor" stroke-width="1.8" stroke-dasharray="2.6 2.6"/>'}
def page(t):
    r, es = t["root"], t["lang"] == "es"
    num = lambda x, d=0: f"{x:.{d}f}".replace(".", "," if es else ".")
    li = lambda xs: "".join(f"<li>{x}</li>" for x in xs)
    mark = lambda k, of: f'<td data-of="{of}"><span class="mark {k}"><svg viewBox="0 0 16 16" aria-hidden="true">{SVG[k]}</svg><b>{t[k]}</b></span></td>' if k else f'<td class="none" data-of="{of}">–</td>'
    picture = lambda n, alt: (f'<picture><source srcset="{r}img/{n}_{t["lang"]}_dark.webp" media="(prefers-color-scheme:dark)">'
                              f'<img class="shot" src="{r}img/{n}_{t["lang"]}.webp" width="1800" height="1120" loading="lazy" alt="{alt}"></picture>')
    does = "".join(f"<article class=\"does\"><div>{picture(n, alt)}</div><div><h3>{h}</h3><p>{p}</p></div></article>" for n, h, p, alt in t["does"])
    bar = lambda k, share, colour, value, tip, more="": (f'<div class="bar" tabindex="0" data-tip="{tip}"><span>{k}</span><u><i style="width:{share:.1f}%;background:{colour}"{more}></i></u>'
                                                         f'<b class="num">{value}</b></div>')
    low, high = CABLE
    spread = f"linear-gradient(90deg,var(--cable) {100 * low / high:.0f}%,color-mix(in srgb,var(--cable) 55%,var(--card)) 0)"
    parts = [6.4, 0.65, 0.65, 0.27]
    pins = [(110, 236, "10:42", 1), (275, 124, "11:20", 2), (440, 236, "12:05", 3), (605, 124, "19:48", 4)]
    track = "M16 120C50 130 64 236 110 236S215 124 275 124 380 236 440 236 545 124 605 124 676 190 706 196"
    # the photos go on the outer side of each bend, away from the track
    drawing = "".join(f'<line x1="{x}" y1="{y}" x2="{x}" y2="{y - 24 if y < 200 else y + 24}" stroke="var(--clay)" stroke-width="2"/><circle cx="{x}" cy="{y}" r="7" fill="var(--clay)" stroke="var(--card)" stroke-width="2.5"/>'
                      f'<image href="{r}img/place{n}.jpg" x="{x - 64}" y="{y - 109 if y < 200 else y + 24}" width="128" height="85"/>'
                      f'<text x="{x}" y="{y + 26 if y < 200 else y - 16}" text-anchor="middle" font-size="15" fill="var(--soft)">{when}</text>' for x, y, when, n in pins)
    return f"""<!DOCTYPE html>
<html lang="{t['lang']}">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width,initial-scale=1">
<title>{t['title']}</title>
<meta name="description" content="{t['description']}">
<meta property="og:title" content="{t['title']}"><meta property="og:description" content="{t['description']}">
<meta property="og:type" content="website"><meta property="og:image" content="https://cedarcreeks.github.io/Fujilink/img/film_{t['lang']}.jpg">
<link rel="alternate" hreflang="en" href="https://cedarcreeks.github.io/Fujilink/"><link rel="alternate" hreflang="es" href="https://cedarcreeks.github.io/Fujilink/es/">
<link rel="icon" href="{r}img/icon.png">
<style>{CSS}</style>
</head>
<body>
<header class="hero"><div class="wrap">
<nav><img src="{r}img/icon.png" alt=""><b>Fujilink</b><a class="links" href="#does">{t['nav'][0]}</a><a class="links" href="#speed">{t['nav'][1]}</a><a class="links" href="#works">{t['nav'][2]}</a><a href="{t['other']}" hreflang="{'en' if es else 'es'}">{t['other_name']}</a><a href="{REPO}">GitHub</a></nav>
<div class="top"><div><h1>{t['h1']}</h1>
<p class="lead">{t['lead']}</p>
<a class="get" href="{DMG}">{t['get']}</a>
<p class="need">{t['need']}</p></div><img class="fish" src="{r}img/fish.webp" width="620" height="620" alt=""></div>
</div></header>
<main class="wrap">
<div class="film"><video class="shot" controls muted loop playsinline preload="metadata" width="1280" height="860" poster="{r}img/film_{t['lang']}.jpg" src="{r}img/film_{t['lang']}.mp4" aria-label="{t['alt']}"></video></div>
<ul class="facts">{''.join(f'<li><b>{a}</b><span>{b}</span></li>' for a, b in t['facts'])}</ul>
<section><h2>{t['how']}</h2><ol class="steps">{''.join(f'<li><h3>{a}</h3><p>{b}</p></li>' for a, b in t['steps'])}</ol></section>
<section id="does"><h2>{t['does_h']}</h2>{does}
<article class="does"><div><svg class="shot" viewBox="0 0 720 360" role="img" aria-label="{t['places'][2]}" style="background:var(--card)"><g fill="none" stroke="var(--line)" stroke-width="2"><path d="M-10 90C120 20 220 60 330 40S560 30 730 -10"/><path d="M-10 150C100 70 230 110 340 84S590 80 730 30"/><path d="M-10 300C160 330 270 270 400 318S610 300 730 250"/><path d="M-10 350C160 372 290 320 410 356S620 348 730 306"/></g><path d="{track}" fill="none" stroke="var(--clay)" stroke-width="4" stroke-linecap="round" stroke-dasharray="1 9"/>{drawing}</svg></div><div><h3>{t['places'][0]}</h3><p>{t['places'][1]}</p></div></article>
<article class="does"><div><pre tabindex="0"><b>$</b> fujilink-cli cards
X-T30 II
<b>$</b> fujilink-cli copy ~/Pictures/Trip --card "X-T30 II"
<i>X-T30 II: 24 files</i>
DSCF8924.JPG  49572 bytes  1200×800  → ~/Pictures/Trip/DSCF8924.JPG
DSCF8919.RAF  6006469 bytes  1200×800  → ~/Pictures/Trip/DSCF8919.RAF</pre></div><div><h3>{t['term'][0]}</h3><p>{t['term'][1].format(repo=REPO)}</p></div></article>
</section>
<section id="speed"><h2>{t['fast_h']}</h2><p>{t['fast_p']}</p>
<div class="grid">
<div class="panel"><h3>{t['copy_h']}</h3><p class="small">{t['copy_u']}</p>{bar(t['cable'], 100, spread, f'{low}–{high}', t['tips'][0])}{bar(t['wifi'], 100 * WIFI / high, 'var(--wifi)', num(WIFI, 1), t['tips'][1])}<p class="small">{t['copy_n']}</p></div>
<div class="panel list"><h3>{t['list_h']}</h3><p class="small">{t['list_u']}</p>{bar(t['usual'], 100, 'var(--rest)', '28', t['tips'][2])}{bar(t['ours'], 100 * .8 / 28, 'var(--cable)', num(.8, 1), t['tips'][3])}<p class="small">{t['list_n']}</p></div>
<div class="panel wide"><h3>{t['where_h']}</h3><div class="stack" aria-hidden="true">{''.join(f'<i style="flex:{x} 0 0"></i>' for x in parts)}</div>
<ul class="key">{''.join(f'<li><b class="num">{num(x, 1 if x > 1 else 2)} s</b>{w}</li>' for x, w in zip(parts, t['where']))}</ul><p class="small">{t['where_n']}</p></div>
<div class="panel wide calc"><h3><label for="n">{t['calc_h']}</label></h3><p><output class="num" for="n" id="how">60</output> {t['calc_l']}</p><input type="range" id="n" min="1" max="300" value="60">
<div class="bar"><span>{t['wifi']}</span><u><i id="w" style="width:20%;background:var(--wifi)"></i></u><b class="num" id="wt">8 {t['mins'][0]}</b></div>
<div class="bar"><span>{t['cable']}</span><u><i id="c" style="width:2%;background:var(--cable)"></i></u><b class="num" id="ct">41–49 {t['mins'][1]}</b></div><p class="small">{t['calc_n']}</p></div>
</div>
<details><summary>{t['table']}</summary><div class="scroll"><table class="figures"><thead><tr>{''.join(f'<th scope="col">{x}</th>' for x in t['table_head'])}</tr></thead><tbody>{''.join(f'<tr><th scope="row">{a}</th><td>{b}</td><td>{c}</td></tr>' for a, b, c in t['table_rows'])}</tbody></table></div><p><a href="{REPO}/blob/main/docs/PROTOCOL.md">{t['table_a']}</a></p></details>
</section>
<section id="works"><h2>{t['works_h']}</h2>
<div class="grid"><div class="panel wide"><h3>{t['ways_h']}</h3><table class="marks"><thead><tr>{''.join(f'<th scope="col">{x}</th>' if x else '<td></td>' for x in t['ways_head'])}</tr></thead><tbody>{''.join(f'<tr><th scope="row">{a}<span>{b}</span></th>{"".join(map(mark, m, t["ways_head"][1:]))}</tr>' for a, b, m, _ in t['ways'])}</tbody></table>
{''.join(f'<p class="small">{n}</p>' for *_, n in t['ways'] if n)}
<ul class="cams">{''.join(f'<li><span class="small">{a}</span><b>{b}</b><span class="small">{c}</span></li>' for a, b, c in t['cams'])}</ul><p><a href="{REPO}/issues/new?template=camera.yml">{t['tell']}</a></p></div>
<div class="panel wide"><h3>{t['apps_h']}</h3><p>{t['apps_p']}</p><table class="marks"><thead><tr>{''.join(f'<th scope="col">{x}</th>' for x in t['apps_head'])}</tr></thead><tbody>{''.join(f'<tr><th scope="row">{a}{f"<span>{b}</span>" if b else ""}</th>{"".join(map(mark, m, t["apps_head"][1:]))}</tr>' for a, b, m in t['apps'])}</tbody></table><p class="small">{t['apps_n']}</p></div>
<div class="panel wide"><h3>{t['mac_h']}</h3><ul class="macs">{''.join(f'<li><b>{a}</b><span>{b}</span></li>' for a, b in t['macs'])}</ul></div></div>
</section>
<section><h2>{t['only_h']}</h2><p>{t['only_p']}</p>
<div class="grid"><div class="panel"><h3>{t['can_h']}</h3><ul class="words">{li(t['can'])}</ul></div><div class="panel"><h3>{t['cannot_h']}</h3><ul class="words never">{li(t['cannot'])}</ul></div></div>
<p class="after">{t['only_n']} <a href="{REPO}/blob/main/SECURITY.md">{t['only_a']}</a></p><p>{t['priv']}</p></section>
<section><div class="panel"><h2>{t['open_h']}</h2><p>{t['open_p']}</p><ol class="plain">{li(t['open_s'])}</ol></div></section>
<section class="last"><a class="get" href="{DMG}">{t['get']}</a><p class="small">{t['need']}</p></section>
</main>
<footer><div class="wrap"><p>{t['foot']}</p><p>{t['photos']}</p><p><a href="{REPO}">{t['code']}</a> · <a href="{REPO}/issues">{t['issues']}</a></p></div></footer>
<script>
const $=i=>document.getElementById(i),time=s=>s<60?Math.round(s)+" {t['mins'][1]}":Math.floor(Math.round(s)/60)+" {t['mins'][0]}"+(Math.round(s)%60?" "+Math.round(s)%60+" {t['mins'][1]}":"")
function work(){{const n=+$("n").value,w=n*{EACH},a=n*{PHOTO}/{high},b=n*{PHOTO}/{low},m=300*{EACH};$("how").textContent=n;$("wt").textContent=time(w);
$("ct").textContent=b<60?Math.round(a)==Math.round(b)?time(b):Math.round(a)+"–"+time(b):"{t['upto']}"+time(b);$("w").style.width=100*w/m+"%";$("c").style.width=100*b/m+"%"}}
$("n").addEventListener("input",work);work()
if(!matchMedia("(prefers-reduced-motion:reduce)").matches){{const v=document.querySelector("video");v.addEventListener("loadedmetadata",()=>{{v.currentTime=2.4}},{{once:true}});v.play().catch(()=>{{}})}}
</script>
</body></html>
"""
PAGES = {OUT / "index.html": page(T["en"]), OUT / "es/index.html": page(T["es"])}
assert T["en"].keys() == T["es"].keys() and all(len(T["en"][k]) == len(T["es"][k]) for k in T["en"] if isinstance(T["en"][k], (list, tuple)))
if sys.argv[1:] == ["--check"]:
    bad = [f"{f.relative_to(OUT.parent)}: not what scripts/page.py makes" for f, s in PAGES.items() if not f.is_file() or f.read_text() != s]
    for f, s in PAGES.items():
        here = [x for x in re.findall(r'(?:href|src|srcset|poster)="([^"]+)"', s) if not x.startswith(("https://", "#"))]
        bad += [f"{f.relative_to(OUT.parent)}: there is no {x}" for x in here if not (f.parent / x / ("index.html" if x.endswith("/") else "")).is_file()]
    print("\n".join(bad) or f"page: {len(PAGES)} languages")
    sys.exit(bool(bad))
for f, s in PAGES.items():
    f.parent.mkdir(parents=True, exist_ok=True)
    f.write_text(s)
