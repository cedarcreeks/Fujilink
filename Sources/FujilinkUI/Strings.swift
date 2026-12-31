import Foundation
import FujilinkKit

public enum Language: String, CaseIterable, Sendable {
    case en, es
    public var name: String { self == .en ? "English" : "Español" }
}

/// The app's words in English and Spanish. English unless the person chooses Spanish in the window (kept in the defaults,
/// under `languageKey`), whatever the Mac's language; an app that hosts the window can register its own default for it.
public enum Tx {
    public static let languageKey = "FujilinkLanguage"

    public static func language(in d: UserDefaults = .standard) -> Language { Language(rawValue: d.string(forKey: languageKey) ?? "") ?? .en }

    public static func t(_ key: String, in d: UserDefaults = .standard) -> String {
        (language(in: d) == .es ? es : en)[key] ?? en[key] ?? key
    }

    static func step(_ s: CameraSession.Step) -> String {
        if case let .listing(n) = s { return n == 0 ? t("s.listing") : String(format: t("s.listing.n"), n) }
        return t("s.\(s)")
    }

    /// What went wrong, in words that say what to do next.
    public static func say(_ e: Error, in d: UserDefaults = .standard) -> String {
        func f(_ k: String, _ a: CVarArg...) -> String { String(format: t(k, in: d), arguments: a) }
        switch e {
        case LinkError.cannotConnect: return t("e.connect", in: d)
        case LinkError.notACamera: return t("e.notCamera", in: d)
        case LinkError.refusedUs: return t("e.refused", in: d)
        case LinkError.timedOut("OK on the camera"): return t("e.ok", in: d)
        case LinkError.timedOut("a camera that sends its photos"): return t("e.nobodyCalled", in: d)
        case LinkError.occupied: return t("e.occupied", in: d)
        case LinkError.timedOut: return t("e.silent", in: d)
        case LinkError.closed: return t("e.closed", in: d)
        case LinkError.garbled: return t("e.garbled", in: d)
        case LinkError.answered: return t("e.no", in: d)
        case LinkError.forbidden: return t("e.forbidden", in: d)
        case LinkError.cancelled: return t("e.cancelled", in: d)
        case LinkError.unplugged: return t("e.unplugged", in: d)
        case let LinkError.unreadable(s): return f("e.unreadable", s)
        case is Track.Problem: return t("e.track", in: d)
        case RadioError.off: return t("e.radioOff", in: d)
        case RadioError.notAllowed: return t("e.radioNo", in: d)
        case RadioError.nobody: return t("e.radioNobody", in: d)
        case RadioError.comparing: return t("e.radioCompare", in: d)
        case RadioError.forgotten: return t("e.forgotten", in: d)
        case RadioError.dropped, RadioError.busy, RadioError.refused: return t("e.radioBusy", in: d)
        case RadioError.forbidden: return t("e.forbidden", in: d)
        case let CopyError.damaged(n, _): return f("e.damaged", n)
        case let CopyError.noRoom(n): return f("e.room", n)
        case let CopyError.disk(s): return f("e.disk", s)
        default: return e.localizedDescription
        }
    }

    static let en: [String: String] = [
        "title": "Photos from your Fujifilm camera",
        "readOnly": "Fujilink only reads your photos: it cannot delete them, nor change the camera's settings.",
        "byCable": "By cable, or with the card in the Mac", "byWifi": "By the camera's Wi-Fi", "open": "Open %@", "back": "Back",
        "cable.none": "The fastest, and the RAF files come too. Put the card in the Mac, or connect the camera with its cable: in the camera's connection settings, CONNECTION MODE has to be USB CARD READER. A button appears here.",
        "cable.some": "The fastest, and the RAF files come too. Nothing on the card is changed.",
        "unplugged.waiting": "The card or the camera is not connected. Connect it again: Fujilink goes on by itself.",
        "places": "Add places…",
        "places.what": "Choose the GPX file with the way you went, from your phone or watch. The photos that Fujilink has copied to this folder get the place where you were when you took them. Only the copies on the Mac: the camera is not involved.",
        "places.doing": "Adding places: %d of %d", "places.none": "There are no photos copied by Fujilink in this folder.",
        "places.noted": "Photos with their place: %d.", "places.beside": "Photos with their place in a file beside them (.xmp), for programs that read it, such as Lightroom: %d.",
        "places.had": "Photos that already had one, not touched: %d.", "places.away": "Photos taken when the track says nothing: %d.",
        "places.undated": "Photos that do not say when they were taken: %d.", "places.failed": "Photos on which it could not be written: %d.",
        "e.track": "This file is not a GPS track with times. Export it as GPX from the app that recorded it.",
        "byPairing": "Cameras that pair by Bluetooth (X100VI and other recent ones)",
        "pair.what": "These cameras hide their Wi-Fi and turn it on when somebody they know asks. Fujilink asks for that and nothing else, and tells you the network and its password.",
        "pair.warning": "Pairing writes one thing on the camera: the name of this Mac, “Fujilink”, among the devices it knows. It is not known yet whether the camera goes on remembering your phone, or you have to pair it again.",
        "pair.new": "Pair with a camera", "pair.wake": "Turn on the Wi-Fi of %@", "pair.forget": "Forget",
        "pair.on": "The camera's Wi-Fi is on. In the Mac's Wi-Fi menu, choose Other Network…, type this name, choose WPA2 and paste the password. Then press Connect.",
        "pair.on.open": "The camera's Wi-Fi is on. In the Mac's Wi-Fi menu, choose this network. Then press Connect.",
        "pair.network": "Network", "pair.password": "Password", "pair.copy": "Copy",
        "s.radio.looking": "Looking for a camera. On it: Bluetooth/SMARTPHONE SETTING, PAIRING (PAIRING REGISTRATION in earlier ones).",
        "s.radio.comparing": "Compare the number on the camera with the one that macOS shows, and accept on both.",
        "s.radio.asking": "Introducing ourselves…", "s.radio.turningOn": "The camera is turning its Wi-Fi on…",
        "bySending": "RAF by Wi-Fi, with the camera's PC AUTO SAVE",
        "send.what": "Many cameras do not give their RAF files over their own Wi-Fi, but do send them to a computer that they know. Cameras up to 2022 have this function; later ones do not. The camera and the Mac have to be on the same Wi-Fi network, which is not the camera's.",
        "send.1": "Here: press Wait for the camera.",
        "send.2": "Only the first time, on the camera: SET UP, CONNECTION SETTING, PC AUTO SAVE, PC AUTO SAVE SETTING. Choose the network, and then “Fujilink” as the computer.",
        "send.3": "On the camera: press ▶, then MENU/OK, then PC AUTO SAVE.",
        "send.wait": "Wait for the camera", "send.waiting": "The camera has gone. On it: ▶, MENU/OK, PC AUTO SAVE. Fujilink goes on by itself.",
        "s.waitingToBeCalled": "Waiting for the camera to call…", "s.registered": "The camera knows this Mac now. On it: ▶, MENU/OK, PC AUTO SAVE.",
        "step1": "On the camera: press ▶ so that a photo shows, then MENU/OK, then WIRELESS COMMUNICATION (in that menu, not in SET UP).",
        "step2": "On the Mac: in the Wi-Fi menu, choose the network whose name starts with FUJIFILM.",
        "step3": "Here: press Connect. If the camera asks, press OK on it.",
        "noInternet": "While the Mac is on the camera's network it has no internet. It comes back on its own network when you disconnect.",
        "originals": "For full-size photos, the camera's option RESIZE IMAGE FOR SMARTPHONE has to be off (menu: SET UP, CONNECTION SETTING). Only you can change it, on the camera.",
        "connect": "Connect", "disconnect": "Disconnect", "stop": "Stop", "network.yes": "The Mac seems to be on a camera's network.",
        "network.no": "The Mac is not on a camera's network yet.",
        "s.connecting": "Looking for the camera…", "s.greeting": "Introducing ourselves…",
        "s.waitingForOK": "Press OK on the camera to accept “Fujilink”.", "s.openingGallery": "Opening the camera's gallery…",
        "s.listing": "macOS is reading the list, file by file. The first time after plugging the camera in, a thousand take half a minute.", "s.listing.n": "macOS is reading the list: %d %%", "s.ready": "Ready",
        "s.closing": "Saying goodbye to the camera…",
        "s.returning": "The camera has gone. If it is asleep, wake it and enter WIRELESS COMMUNICATION; the Mac has to be on its network. Fujilink goes on by itself.",
        "folder": "Copy to", "choose": "Choose…", "copy": "Copy %d", "copy.unseen": " (%d hidden)", "copyNew": "Copy new", "selectAll": "Select all", "selectNone": "Select none",
        "see": "Show:", "films": "Films",
        "kept": "%d more that the camera does not give over Wi-Fi, usually RAF: for them, a cable or a card reader.",
        "copying": "Copying %d of %d: %@", "listing": "Reading the list: %d of %d", "show": "Show in Finder",
        "empty": "There are no photos on the card.", "photos": "%d photos and films", "already": "already on the Mac",
        "done": "%d copied, %d were already on the Mac.", "failed": "%d could not be copied. They are still on the camera.",
        "reduced": "%d arrived smaller than on the camera: turn off RESIZE IMAGE FOR SMARTPHONE on the camera to get them whole.",
        "returned": "Times the camera left and Fujilink went on by itself: %d.",
        "log": "Show the log", "language": "Language", "retry": "Try again", "simulated": "Simulated camera (for trying the app)",
        "e.connect": "No camera answers. Check that the camera says it is waiting for a connection and that the Mac's Wi-Fi is on its network. If macOS asks to let Fujilink find devices on the local network, allow it.",
        "e.notCamera": "Something answers on this network, but it is not a Fujifilm camera. Check the Mac's Wi-Fi.",
        "e.refused": "The camera did not accept the connection. Leave WIRELESS COMMUNICATION on the camera, enter it again and press Connect.",
        "e.ok": "Nobody pressed OK on the camera. Press Connect to try again.",
        "e.silent": "The camera stopped answering. Leave WIRELESS COMMUNICATION on the camera, enter it again and press Connect.",
        "e.closed": "The camera ended the connection. It may have gone to sleep: wake it, enter WIRELESS COMMUNICATION and press Connect.",
        "e.garbled": "The camera answered something Fujilink does not understand, so it stopped. The log says what.",
        "e.no": "The camera answered no. Nothing has changed on it. The log says to what.",
        "e.forbidden": "Fujilink stopped an order that is not on its list. Nothing was sent. The log says which.",
        "e.cancelled": "Stopped.",
        "e.radioOff": "Bluetooth is off on this Mac.",
        "e.radioNo": "macOS does not let Fujilink use Bluetooth. You can change it in System Settings, Privacy & Security, Bluetooth.",
        "e.radioNobody": "No camera answers over Bluetooth. It has to be on and near, and to pair, in PAIRING.",
        "e.radioCompare": "The numbers were not accepted in time. Try again.",
        "e.forgotten": "The camera and the Mac do not know each other any more. Remove the camera in the Mac's Bluetooth settings, if it is there, and pair again.",
        "e.radioBusy": "The camera did not turn its Wi-Fi on. If it has a cable connected, unplug it; turn the camera off and on, and try again.",
        "e.nobodyCalled": "No camera has called. It has to be on the same Wi-Fi network as the Mac, and know it as “Fujilink”.",
        "e.occupied": "Another program is already waiting for cameras on this Mac, probably Fujifilm's PC AutoSave. Close it and try again.",
        "e.unplugged": "The card or the camera is no longer connected to the Mac. Connect it again.",
        "e.unreadable": "macOS could not read the card: %@",
        "e.damaged": "%@ arrived damaged and was discarded. It is still on the camera.",
        "e.cuts": "%@: the camera ended the connection three times at the same point.",
        "e.denied": "%@: the camera refused it three times.",
        "e.changed": "The camera is back, but its card is not as it was. What you had chosen is chosen again as it appears in the list: look at it and press Copy.",
        "e.room": "There is no room on the Mac for %@.", "e.disk": "It could not be written: %@",
        "about": "About", "about.by": "By CedarLabs. MIT License.", "about.what": "Not affiliated with FUJIFILM. The connection was worked out with the help of fujikit and libfuji.",
    ]

    static let es: [String: String] = [
        "title": "Las fotos de tu cámara Fujifilm",
        "readOnly": "Fujilink sólo lee tus fotos: no puede borrarlas ni cambiar los ajustes de la cámara.",
        "byCable": "Con el cable, o con la tarjeta en el Mac", "byWifi": "Con el wifi de la cámara", "open": "Abrir %@", "back": "Volver",
        "cable.none": "Lo más rápido, y llegan también los RAF. Mete la tarjeta en el Mac o conecta la cámara con su cable: en los ajustes de conexión de la cámara, el modo de conexión tiene que ser el de lector de tarjetas USB (USB CARD READER). Aquí aparecerá un botón.",
        "cable.some": "Lo más rápido, y llegan también los RAF. En la tarjeta no se cambia nada.",
        "unplugged.waiting": "La tarjeta o la cámara no está conectada. Vuelve a conectarla: Fujilink sigue solo.",
        "places": "Añadir lugares…",
        "places.what": "Elige el fichero GPX con el camino que hiciste, del móvil o del reloj. Las fotos que Fujilink ha copiado a esta carpeta reciben el lugar donde estabas al hacerlas. Sólo las copias del Mac: la cámara no interviene.",
        "places.doing": "Añadiendo lugares: %d de %d", "places.none": "En esta carpeta no hay fotos copiadas por Fujilink.",
        "places.noted": "Fotos con su lugar: %d.", "places.beside": "Fotos con su lugar en un fichero al lado (.xmp), para programas que lo leen, como Lightroom: %d.",
        "places.had": "Fotos que ya tenían uno, sin tocar: %d.", "places.away": "Fotos hechas cuando el recorrido no dice nada: %d.",
        "places.undated": "Fotos que no dicen cuándo se hicieron: %d.", "places.failed": "Fotos en las que no se pudo escribir: %d.",
        "e.track": "Este fichero no es un recorrido GPS con horas. Expórtalo como GPX desde la app que lo grabó.",
        "byPairing": "Cámaras que se emparejan por Bluetooth (X100VI y otras recientes)",
        "pair.what": "Estas cámaras esconden su wifi y lo encienden cuando se lo pide alguien que conocen. Fujilink pide eso y nada más, y te dice la red y su contraseña.",
        "pair.warning": "Emparejar escribe una sola cosa en la cámara: el nombre de este Mac, «Fujilink», entre los aparatos que conoce. Aún no se sabe si la cámara sigue recordando tu móvil o si habrá que emparejarlo otra vez.",
        "pair.new": "Emparejar una cámara", "pair.wake": "Encender el wifi de la %@", "pair.forget": "Olvidar",
        "pair.on": "El wifi de la cámara está encendido. En el menú de wifi del Mac, elige Otra red…, escribe este nombre, elige WPA2 y pega la contraseña. Después pulsa Conectar.",
        "pair.on.open": "El wifi de la cámara está encendido. En el menú de wifi del Mac, elige esta red. Después pulsa Conectar.",
        "pair.network": "Red", "pair.password": "Contraseña", "pair.copy": "Copiar",
        "s.radio.looking": "Buscando una cámara. En ella: ajustes de Bluetooth y smartphone, emparejamiento (PAIRING).",
        "s.radio.comparing": "Compara el número de la cámara con el que enseña macOS y acepta en los dos.",
        "s.radio.asking": "Presentándose…", "s.radio.turningOn": "La cámara está encendiendo su wifi…",
        "bySending": "RAF por wifi, con el PC AUTO SAVE de la cámara",
        "send.what": "Muchas cámaras no dan sus RAF por su propio wifi, pero sí los envían a un ordenador que conocen. Tienen esta función las cámaras de hasta 2022; las posteriores, no. La cámara y el Mac tienen que estar en la misma red wifi, que no es la de la cámara.",
        "send.1": "Aquí: pulsa Esperar a la cámara.",
        "send.2": "Sólo la primera vez, en la cámara: menú de configuración, AJUSTE DE CONEXIÓN, y en él la función de guardado automático en el PC (PC AUTO SAVE) y su ajuste. Elige la red y, después, «Fujilink» como ordenador.",
        "send.3": "En la cámara: pulsa ▶, luego MENU/OK y luego PC AUTO SAVE.",
        "send.wait": "Esperar a la cámara", "send.waiting": "La cámara se ha ido. En ella: ▶, MENU/OK, PC AUTO SAVE. Fujilink sigue solo.",
        "s.waitingToBeCalled": "Esperando a que llame la cámara…", "s.registered": "La cámara ya conoce este Mac. En ella: ▶, MENU/OK, PC AUTO SAVE.",
        "step1": "En la cámara: pulsa ▶ para que se vea una foto, luego MENU/OK y luego COMUNICACIÓN INALÁMBRICA (en ese menú, no en el de configuración).",
        "step2": "En el Mac: en el menú del wifi, elige la red cuyo nombre empieza por FUJIFILM.",
        "step3": "Aquí: pulsa Conectar. Si la cámara pregunta, pulsa OK en ella.",
        "noInternet": "Mientras el Mac está en la red de la cámara no tiene internet. Vuelve a su red al desconectar.",
        "originals": "Para recibir las fotos enteras, la opción de la cámara CAMBIAR TAMAÑO PARA SMARTPHONE tiene que estar desactivada (menú de configuración, AJUSTE DE CONEXIÓN). Sólo la puedes cambiar tú, en la cámara.",
        "connect": "Conectar", "disconnect": "Desconectar", "stop": "Parar", "network.yes": "El Mac parece estar en la red de una cámara.",
        "network.no": "El Mac todavía no está en la red de una cámara.",
        "s.connecting": "Buscando la cámara…", "s.greeting": "Presentándose…",
        "s.waitingForOK": "Pulsa OK en la cámara para aceptar «Fujilink».", "s.openingGallery": "Abriendo la galería de la cámara…",
        "s.listing": "macOS está leyendo la lista, archivo por archivo. La primera vez tras enchufar la cámara, unos mil tardan medio minuto.", "s.listing.n": "macOS está leyendo la lista: %d %%", "s.ready": "Listo",
        "s.closing": "Despidiéndose de la cámara…",
        "s.returning": "La cámara se ha ido. Si se ha dormido, despiértala y entra en COMUNICACIÓN INALÁMBRICA; el Mac tiene que estar en su red. Fujilink sigue solo.",
        "folder": "Copiar a", "choose": "Elegir…", "copy": "Copiar %d", "copy.unseen": " (%d sin ver)", "copyNew": "Copiar lo nuevo", "selectAll": "Elegir todo", "selectNone": "Quitar la selección",
        "see": "Ver:", "films": "Vídeos",
        "kept": "%d más que la cámara no da por wifi, normalmente RAF: para ellos, cable o lector de tarjetas.",
        "copying": "Copiando %d de %d: %@", "listing": "Leyendo la lista: %d de %d", "show": "Ver en el Finder",
        "empty": "No hay fotos en la tarjeta.", "photos": "%d fotos y vídeos", "already": "ya está en el Mac",
        "done": "%d copiadas; %d ya estaban en el Mac.", "failed": "%d no se pudieron copiar. Siguen en la cámara.",
        "reduced": "%d llegaron más pequeñas que en la cámara: desactiva CAMBIAR TAMAÑO PARA SMARTPHONE en la cámara para recibirlas enteras.",
        "returned": "Veces que la cámara se fue y Fujilink siguió solo: %d.",
        "log": "Ver el registro", "language": "Idioma", "retry": "Volver a intentarlo", "simulated": "Cámara simulada (para probar la app)",
        "e.connect": "No responde ninguna cámara. Mira que la cámara diga que espera una conexión y que el wifi del Mac esté en su red. Si macOS pregunta si Fujilink puede buscar dispositivos en la red local, acéptalo.",
        "e.notCamera": "En esta red responde algo, pero no es una cámara Fujifilm. Mira el wifi del Mac.",
        "e.refused": "La cámara no aceptó la conexión. Sal de COMUNICACIÓN INALÁMBRICA en la cámara, vuelve a entrar y pulsa Conectar.",
        "e.ok": "Nadie pulsó OK en la cámara. Pulsa Conectar para volver a intentarlo.",
        "e.silent": "La cámara dejó de responder. Sal de COMUNICACIÓN INALÁMBRICA en la cámara, vuelve a entrar y pulsa Conectar.",
        "e.closed": "La cámara cerró la conexión. Puede que se haya dormido: despiértala, entra en COMUNICACIÓN INALÁMBRICA y pulsa Conectar.",
        "e.garbled": "La cámara respondió algo que Fujilink no entiende y se paró. El registro dice qué.",
        "e.no": "La cámara dijo que no. No ha cambiado nada en ella. El registro dice a qué.",
        "e.forbidden": "Fujilink paró una orden que no está en su lista. No se envió nada. El registro dice cuál.",
        "e.cancelled": "Parado.",
        "e.radioOff": "El Bluetooth de este Mac está apagado.",
        "e.radioNo": "macOS no deja a Fujilink usar el Bluetooth. Se cambia en Ajustes del Sistema, Privacidad y seguridad, Bluetooth.",
        "e.radioNobody": "Ninguna cámara contesta por Bluetooth. Tiene que estar encendida y cerca, y, para emparejarla, en su menú de emparejamiento.",
        "e.radioCompare": "Los números no se aceptaron a tiempo. Vuelve a intentarlo.",
        "e.forgotten": "La cámara y el Mac ya no se conocen. Quita la cámara de los ajustes de Bluetooth del Mac, si está, y emparéjala otra vez.",
        "e.radioBusy": "La cámara no encendió su wifi. Si tiene un cable conectado, quítalo; apaga y enciende la cámara y vuelve a intentarlo.",
        "e.nobodyCalled": "No ha llamado ninguna cámara. Tiene que estar en la misma red wifi que el Mac, y conocerlo como «Fujilink».",
        "e.occupied": "Otro programa ya está esperando a las cámaras en este Mac, seguramente el PC AutoSave de Fujifilm. Ciérralo y vuelve a intentarlo.",
        "e.unplugged": "La tarjeta o la cámara ya no está conectada al Mac. Vuelve a conectarla.",
        "e.unreadable": "macOS no pudo leer la tarjeta: %@",
        "e.damaged": "%@ llegó dañada y se descartó. Sigue en la cámara.",
        "e.cuts": "%@: la cámara cerró la conexión tres veces en el mismo punto.",
        "e.denied": "%@: la cámara la ha negado tres veces.",
        "e.changed": "La cámara ha vuelto, pero su tarjeta no está como estaba. Lo que habías elegido se vuelve a elegir según aparece en la lista: míralo y pulsa Copiar.",
        "e.room": "No hay sitio en el Mac para %@.", "e.disk": "No se pudo escribir: %@",
        "about": "Acerca de", "about.by": "De CedarLabs. Licencia MIT.", "about.what": "Sin relación con FUJIFILM. La conexión se entendió con la ayuda de fujikit y libfuji.",
    ]
    public static var tables: [[String: String]] { [en, es] }
}
