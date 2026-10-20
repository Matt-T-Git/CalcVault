#!/usr/bin/env python3
"""Write Resources/<locale>.lproj/Localizable.strings(+dict) and InfoPlist.strings.

Do not emit String Catalogs. Xcode's .xcstrings editor leaks tens or hundreds
of GB on this catalog and pauses the IDE.

English keys match String(localized:) / Text() source. Memory is the hidden
vault (not a calculator register). Calc stays untranslated. Face ID is kept.
"""

from __future__ import annotations

import plistlib
from pathlib import Path

LOCALES = ("en", "es", "fr", "de", "pt-BR", "nl", "ar")
AR_PLURAL = ("zero", "one", "two", "few", "many", "other")
WESTERN_PLURAL = ("one", "other")

ROOT = Path(__file__).resolve().parents[1]
RESOURCES = ROOT / "Resources"
LEGACY_CATALOGS = (
    RESOURCES / "Localizable.xcstrings",
    RESOURCES / "InfoPlist.xcstrings",
)

strings: dict[str, dict] = {}


def unit(value: str) -> dict:
    return {"stringUnit": {"state": "translated", "value": value}}


def add(
    key: str,
    comment: str,
    *,
    es: str,
    fr: str,
    de: str,
    pt: str,
    nl: str,
    ar: str,
    en: str | None = None,
) -> None:
    if key in strings:
        raise SystemExit(f"Duplicate key: {key!r}")
    entry: dict = {}
    if comment:
        entry["comment"] = comment
    entry["localizations"] = {
        "en": unit(en if en is not None else key),
        "es": unit(es),
        "fr": unit(fr),
        "de": unit(de),
        "pt-BR": unit(pt),
        "nl": unit(nl),
        "ar": unit(ar),
    }
    strings[key] = entry


def add_plural(key: str, comment: str, forms: dict[str, dict[str, str]]) -> None:
    if key in strings:
        raise SystemExit(f"Duplicate key: {key!r}")
    missing = [loc for loc in LOCALES if loc not in forms]
    if missing:
        raise SystemExit(f"Plural {key!r} missing locales: {missing}")
    for loc, cats in forms.items():
        needed = AR_PLURAL if loc == "ar" else WESTERN_PLURAL
        absent = [c for c in needed if c not in cats]
        if absent:
            raise SystemExit(f"Plural {key!r} {loc} missing {absent}")
    locs = {
        loc: {
            "variations": {
                "plural": {cat: unit(value) for cat, value in cats.items()}
            }
        }
        for loc, cats in forms.items()
    }
    entry: dict = {}
    if comment:
        entry["comment"] = comment
    entry["localizations"] = locs
    strings[key] = entry


def add_count_name_plural(
    key: str,
    comment: str,
    templates: dict[str, str],
    count_forms: dict[str, dict[str, str]],
) -> None:
    """Pluralize a count while a second %@ argument (folder name) is always present.

    Arabic zero/one/two omit the number. A top-level plural would drop argument 1.
    Substitutions keep both the count and the folder name declared.
    """
    if key in strings:
        raise SystemExit(f"Duplicate key: {key!r}")
    missing = [loc for loc in LOCALES if loc not in templates or loc not in count_forms]
    if missing:
        raise SystemExit(f"Count-name plural {key!r} missing locales: {missing}")
    locs: dict[str, dict] = {}
    for loc in LOCALES:
        cats = count_forms[loc]
        needed = AR_PLURAL if loc == "ar" else WESTERN_PLURAL
        absent = [c for c in needed if c not in cats]
        if absent:
            raise SystemExit(f"Count-name plural {key!r} {loc} missing {absent}")
        locs[loc] = {
            "stringUnit": {"state": "translated", "value": templates[loc]},
            "substitutions": {
                "count": {
                    "argNum": 1,
                    "formatSpecifier": "lld",
                    "variations": {
                        "plural": {cat: unit(value) for cat, value in cats.items()}
                    },
                },
                "name": {
                    "argNum": 2,
                    "formatSpecifier": "@",
                    "variations": {
                        "plural": {
                            "other": unit("%arg"),
                        }
                    },
                },
            },
        }
    entry: dict = {}
    if comment:
        entry["comment"] = comment
    entry["localizations"] = locs
    strings[key] = entry


def build() -> None:
    common()
    settings()
    panic()
    errors()
    viewmodel()
    vault_home()
    calculator()
    media()
    metadata()
    intro()
    plurals()


def common() -> None:
    add("Cancel", "Dismisses the current sheet or dialog.", es="Cancelar", fr="Annuler", de="Abbrechen", pt="Cancelar", nl="Annuleer", ar="إلغاء")
    add("Done", "Closes a finished screen.", es="Listo", fr="OK", de="Fertig", pt="OK", nl="Gereed", ar="تم")
    add("Close", "Leaves the media viewer.", es="Cerrar", fr="Fermer", de="Schließen", pt="Fechar", nl="Sluit", ar="إغلاق")
    add("Save", "Commits the current change.", es="Guardar", fr="Enregistrer", de="Sichern", pt="Salvar", nl="Bewaar", ar="حفظ")
    add("Create", "Creates a folder or vault item.", es="Crear", fr="Créer", de="Erstellen", pt="Criar", nl="Maak", ar="إنشاء")
    add("Delete", "Permanently removes the selection.", es="Eliminar", fr="Supprimer", de="Löschen", pt="Apagar", nl="Verwijder", ar="حذف")
    add("Share", "Exports a temporary copy.", es="Compartir", fr="Partager", de="Teilen", pt="Compartilhar", nl="Deel", ar="مشاركة")
    add("Restore", "Returns items to Photos.", es="Restaurar", fr="Restaurer", de="Wiederherstellen", pt="Restaurar", nl="Zet terug", ar="استعادة")
    add("Settings", "Opens app settings.", es="Ajustes", fr="Réglages", de="Einstellungen", pt="Ajustes", nl="Instellingen", ar="الإعدادات")
    add("Vault", "In-app title after unlock. Same store as Memory.", es="Bóveda", fr="Coffre", de="Tresor", pt="Cofre", nl="Kluis", ar="الخزنة")
    add("Memory", "Disguise: in-universe name for the encrypted vault, not a calculator register.", es="Memoria", fr="Mémoire", de="Speicher", pt="Memória", nl="Geheugen", ar="الذاكرة")
    add("Calculator", "Visible calculator chrome and VoiceOver announcement.", es="Calculadora", fr="Calculatrice", de="Taschenrechner", pt="Calculadora", nl="Rekenmachine", ar="الآلة الحاسبة")
    add("Continue", "Advances setup.", es="Continuar", fr="Continuer", de="Weiter", pt="Continuar", nl="Ga door", ar="متابعة")
    add("Back", "Returns to the previous screen.", es="Atrás", fr="Retour", de="Zurück", pt="Voltar", nl="Terug", ar="رجوع")
    add("OK", "Acknowledges an alert.", es="OK", fr="OK", de="OK", pt="OK", nl="OK", ar="حسنًا")
    add("Error", "Alert title when something failed.", es="Error", fr="Erreur", de="Fehler", pt="Erro", nl="Fout", ar="خطأ")
    add("Off", "A setting is disabled.", es="Desactivado", fr="Désactivé", de="Aus", pt="Desativado", nl="Uit", ar="إيقاف")
    add("On", "A setting is enabled.", es="Activado", fr="Activé", de="An", pt="Ativado", nl="Aan", ar="تشغيل")
    add("Immediately", "Auto-lock option.", es="Al instante", fr="Immédiatement", de="Sofort", pt="Imediatamente", nl="Direct", ar="فورًا")
    add("30 seconds", "Duration option.", es="30 segundos", fr="30 secondes", de="30 Sekunden", pt="30 segundos", nl="30 seconden", ar="٣٠ ثانية")
    add("1 minute", "Duration option.", es="1 minuto", fr="1 minute", de="1 Minute", pt="1 minuto", nl="1 minuut", ar="دقيقة واحدة")
    add("5 minutes", "Duration option.", es="5 minutos", fr="5 minutes", de="5 Minuten", pt="5 minutos", nl="5 minuten", ar="٥ دقائق")
    add("15 minutes", "Duration option.", es="15 minutos", fr="15 minutes", de="15 Minuten", pt="15 minutos", nl="15 minuten", ar="١٥ دقيقة")
    add("Dark", "Appearance mode.", es="Oscuro", fr="Sombre", de="Dunkel", pt="Escuro", nl="Donker", ar="داكن")
    add("Light", "Appearance mode.", es="Claro", fr="Clair", de="Hell", pt="Claro", nl="Licht", ar="فاتح")
    add("System", "Follow the device appearance.", es="Sistema", fr="Système", de="System", pt="Sistema", nl="Systeem", ar="النظام")
    add("Orange", "App Color swatch.", es="Naranja", fr="Orange", de="Orange", pt="Laranja", nl="Oranje", ar="برتقالي")
    add("Red", "App Color swatch.", es="Rojo", fr="Rouge", de="Rot", pt="Vermelho", nl="Rood", ar="أحمر")
    add("Blue", "App Color swatch.", es="Azul", fr="Bleu", de="Blau", pt="Azul", nl="Blauw", ar="أزرق")
    add("Teal", "App Color swatch.", es="Verde azulado", fr="Sarcelle", de="Petrol", pt="Azul-petróleo", nl="Blauwgroen", ar="أزرق مخضر")
    add("Green", "App Color swatch.", es="Verde", fr="Vert", de="Grün", pt="Verde", nl="Groen", ar="أخضر")
    add("Purple", "App Color swatch.", es="Morado", fr="Violet", de="Violett", pt="Roxo", nl="Paars", ar="بنفسجي")
    add("Pink", "App Color swatch.", es="Rosa", fr="Rose", de="Pink", pt="Rosa", nl="Roze", ar="وردي")
    add("Selected", "Accessibility value for a selected control.", es="Seleccionado", fr="Sélectionné", de="Ausgewählt", pt="Selecionado", nl="Geselecteerd", ar="محدَّد")
    add("Not selected", "Accessibility value for an unselected control.", es="No seleccionado", fr="Non sélectionné", de="Nicht ausgewählt", pt="Não selecionado", nl="Niet geselecteerd", ar="غير محدَّد")
    add("Appearance", "Settings section.", es="Apariencia", fr="Apparence", de="Erscheinungsbild", pt="Aparência", nl="Weergave", ar="المظهر")
    add("App Color", "Accent colour for buttons and tints. Not a theme.", es="Color de la app", fr="Couleur de l’app", de="App-Farbe", pt="Cor do app", nl="Appkleur", ar="لون التطبيق")
    add("App Icon", "Home Screen icon setting.", es="Icono de la app", fr="Icône de l’app", de="App-Symbol", pt="Ícone do app", nl="App-icoon", ar="أيقونة التطبيق")
    add("Security", "Settings section.", es="Seguridad", fr="Sécurité", de="Sicherheit", pt="Segurança", nl="Beveiliging", ar="الأمان")
    add("Favourites", "British source spelling. Saved-items filter.", es="Favoritos", fr="Favoris", de="Favoriten", pt="Favoritos", nl="Favorieten", ar="المفضلة")
    add("All", "Library filter and media segment.", es="Todo", fr="Tout", de="Alle", pt="Tudo", nl="Alles", ar="الكل")
    add("Photos", "Media type and Apple Photos app name where used as a destination.", es="Fotos", fr="Photos", de="Fotos", pt="Fotos", nl="Foto’s", ar="الصور")
    add("Videos", "Media segment.", es="Vídeos", fr="Vidéos", de="Videos", pt="Vídeos", nl="Video’s", ar="الفيديو")
    add("Audio", "Media segment, item type, and metadata section.", es="Audio", fr="Audio", de="Audio", pt="Áudio", nl="Audio", ar="الصوت")
    add("Files", "Media segment and Apple Files app.", es="Archivos", fr="Fichiers", de="Dateien", pt="Arquivos", nl="Bestanden", ar="الملفات")
    add("Select", "Enters multi-select.", es="Seleccionar", fr="Sélectionner", de="Auswählen", pt="Selecionar", nl="Selecteer", ar="تحديد")
    add("Select All", "Selects every visible item.", es="Seleccionar todo", fr="Tout sélectionner", de="Alle auswählen", pt="Selecionar tudo", nl="Alles selecteren", ar="تحديد الكل")
    add("Deselect All", "Clears the selection.", es="Deseleccionar todo", fr="Tout désélectionner", de="Auswahl aufheben", pt="Desmarcar tudo", nl="Alles deselecteren", ar="إلغاء تحديد الكل")
    add("Rename", "Renames an item or folder.", es="Renombrar", fr="Renommer", de="Umbenennen", pt="Renomear", nl="Hernoem", ar="إعادة التسمية")
    add("Info", "Shows item details.", es="Info", fr="Infos", de="Info", pt="Info", nl="Info", ar="معلومات")
    add("Edit", "Opens image editing.", es="Editar", fr="Modifier", de="Bearbeiten", pt="Editar", nl="Wijzig", ar="تعديل")
    add("Copy", "Copies an image to the clipboard.", es="Copiar", fr="Copier", de="Kopieren", pt="Copiar", nl="Kopieer", ar="نسخ")
    add("Play", "Starts playback.", es="Reproducir", fr="Lecture", de="Wiedergabe", pt="Reproduzir", nl="Speel af", ar="تشغيل")
    add("Pause", "Pauses playback.", es="Pausa", fr="Pause", de="Pause", pt="Pausar", nl="Pauze", ar="إيقاف مؤقت")
    add("Brightness", "Video brightness control.", es="Brillo", fr="Luminosité", de="Helligkeit", pt="Brilho", nl="Helderheid", ar="السطوع")
    add("Volume", "Video volume control.", es="Volumen", fr="Volume", de="Lautstärke", pt="Volume", nl="Volume", ar="مستوى الصوت")
    add("Face ID", "Apple biometric name. Do not translate.", es="Face ID", fr="Face ID", de="Face ID", pt="Face ID", nl="Face ID", ar="Face ID")
    add("Touch ID", "Apple biometric name. Do not translate.", es="Touch ID", fr="Touch ID", de="Touch ID", pt="Touch ID", nl="Touch ID", ar="Touch ID")
    add("Optic ID", "Apple biometric name. Do not translate.", es="Optic ID", fr="Optic ID", de="Optic ID", pt="Optic ID", nl="Optic ID", ar="Optic ID")
    add("Biometrics", "Generic biometric label.", es="Biometría", fr="Biométrie", de="Biometrie", pt="Biometria", nl="Biometrie", ar="المقاييس الحيوية")
    add("Code", "Unlock secret. Prefer over password in UI.", es="Código", fr="Code", de="Code", pt="Código", nl="Code", ar="الرمز")
    add("Calc", "Home-screen app name. Do not translate.", es="Calc", fr="Calc", de="Calc", pt="Calc", nl="Calc", ar="Calc")
    add("Yes", "Boolean metadata value.", es="Sí", fr="Oui", de="Ja", pt="Sim", nl="Ja", ar="نعم")
    add("No", "Boolean metadata value.", es="No", fr="Non", de="Nein", pt="Não", nl="Nee", ar="لا")
    add("More", "Overflow actions.", es="Más", fr="Plus", de="Mehr", pt="Mais", nl="Meer", ar="المزيد")
    add("Move", "Bulk move action.", es="Mover", fr="Déplacer", de="Bewegen", pt="Mover", nl="Verplaats", ar="نقل")
    add("Name", "Rename placeholder and info row.", es="Nombre", fr="Nom", de="Name", pt="Nome", nl="Naam", ar="الاسم")
    add("Hold", "Face-down illustration caption.", es="Mantener", fr="Maintenir", de="Halten", pt="Segurar", nl="Vasthouden", ar="استمر")
    add("Guides", "Settings section for replaying tours.", es="Guías", fr="Guides", de="Anleitungen", pt="Guias", nl="Gidsen", ar="الأدلة")
    add("Erase", "Destructive confirm for wiping a vault.", es="Borrar", fr="Effacer", de="Löschen", pt="Apagar", nl="Wis", ar="محو")
    add("Media", "Segmented media picker label.", es="Contenido", fr="Médias", de="Medien", pt="Mídia", nl="Media", ar="الوسائط")


def settings() -> None:
    add(
        "Unlock Memory with %@ by holding the calculator display, or use the calculator's Unlock with biometrics accessibility action. You can turn this off at any time.",
        "Disguise: Memory is the hidden vault. %@ is Face ID, Touch ID, or Optic ID.",
        es="Desbloquea Memoria con %@ manteniendo pulsada la pantalla de la calculadora, o usa la acción de accesibilidad «Desbloquear con biometría». Puedes desactivarlo en cualquier momento.",
        fr="Déverrouillez Mémoire avec %@ en maintenant l’affichage de la calculatrice, ou utilisez l’action d’accessibilité « Déverrouiller par biométrie ». Vous pouvez le désactiver à tout moment.",
        de="Entsperre Speicher mit %@, indem du die Taschenrechneranzeige gedrückt hältst, oder nutze die VoiceOver-Aktion „Mit Biometrie entsperren“. Du kannst das jederzeit ausschalten.",
        pt="Desbloqueie Memória com %@ pressionando a tela da calculadora, ou use a ação de acessibilidade “Desbloquear com biometria”. Você pode desativar isso a qualquer momento.",
        nl="Ontgrendel Geheugen met %@ door het rekenmachinedisplay ingedrukt te houden, of gebruik de toegankelijkheidsactie ‘Ontgrendelen met biometrie’. Je kunt dit altijd uitzetten.",
        ar="افتح الذاكرة باستخدام %@ بالضغط مطولًا على شاشة الآلة الحاسبة، أو استخدم إجراء تسهيلات الاستخدام «فتح بالمقاييس الحيوية». يمكنك إيقاف ذلك في أي وقت.",
    )
    add(
        "When enabled, screenshots hide decrypted photos and videos, and screen recording or AirPlay hides all of Memory. The app-switcher cover stays on either way.",
        "Disguise: Memory is the hidden vault.",
        es="Si está activado, las capturas ocultan las fotos y los vídeos descifrados, y la grabación de pantalla o AirPlay ocultan toda Memoria. La cubierta del selector de apps se mantiene en cualquier caso.",
        fr="Une fois activé, les captures d’écran masquent les photos et vidéos déchiffrées, et l’enregistrement d’écran ou AirPlay masque toute Mémoire. Le cache du sélecteur d’apps reste actif dans les deux cas.",
        de="Ist der Schutz an, verbergen Screenshots entschlüsselte Fotos und Videos, und Bildschirmaufnahme oder AirPlay verbergen den gesamten Speicher. Die App-Umschalter-Abdeckung bleibt in beiden Fällen aktiv.",
        pt="Quando ativado, as capturas de tela ocultam fotos e vídeos descriptografados, e a gravação de tela ou o AirPlay ocultam toda a Memória. A capa do seletor de apps permanece nos dois casos.",
        nl="Als dit aan staat, verbergen schermafbeeldingen ontcijferde foto’s en video’s, en verbergen schermopname of AirPlay heel Geheugen. De cover in de appkiezer blijft altijd aan.",
        ar="عند التفعيل، تخفي لقطات الشاشة الصور والفيديوهات بعد فك التشفير، ويخفي تسجيل الشاشة أو AirPlay الذاكرة بالكامل. غطاء مبدّل التطبيقات يبقى في الحالتين.",
    )
    add(
        "This reduces casual capture. It can’t stop someone filming your screen, and protection may change with iOS updates. Lock Memory when you’re done.",
        "Disguise: Memory is the hidden vault.",
        es="Esto reduce las capturas casuales. No puede impedir que alguien filme la pantalla, y la protección puede cambiar con las actualizaciones de iOS. Bloquea Memoria cuando termines.",
        fr="Cela limite les captures fortuites. Cela n’empêche pas quelqu’un de filmer l’écran, et la protection peut évoluer avec les mises à jour d’iOS. Verrouillez Mémoire lorsque vous avez terminé.",
        de="Das mindert beiläufiges Mitschneiden. Es hindert niemanden daran, den Bildschirm zu filmen, und der Schutz kann sich mit iOS-Updates ändern. Sperre Speicher, wenn du fertig bist.",
        pt="Isso reduz capturas casuais. Não impede alguém de filmar a tela, e a proteção pode mudar com atualizações do iOS. Bloqueie a Memória quando terminar.",
        nl="Dit beperkt terloopse opnames. Het voorkomt niet dat iemand je scherm filmt, en de bescherming kan met iOS-updates veranderen. Vergrendel Geheugen als je klaar bent.",
        ar="هذا يقلل الالتقاط العابر. لا يمنع أحدًا من تصوير شاشتك، وقد تتغير الحماية مع تحديثات iOS. اقفل الذاكرة عندما تنتهي.",
    )
    add(
        "Adds advanced scientific functions to the calculator. It is off by default.",
        "Calculator settings footer.",
        es="Añade funciones científicas avanzadas a la calculadora. Está desactivado por defecto.",
        fr="Ajoute des fonctions scientifiques avancées à la calculatrice. Désactivé par défaut.",
        de="Fügt dem Taschenrechner erweiterte wissenschaftliche Funktionen hinzu. Standardmäßig aus.",
        pt="Adiciona funções científicas avançadas à calculadora. Fica desativado por padrão.",
        nl="Voegt geavanceerde wetenschappelijke functies toe aan de rekenmachine. Standaard uit.",
        ar="يضيف دوالًا علمية متقدمة إلى الآلة الحاسبة. يكون متوقفًا افتراضيًا.",
    )
    add(
        "Dark is the default. System follows the iPhone or iPad appearance.",
        "Appearance footer.",
        es="Oscuro es el valor por defecto. Sistema sigue el aspecto del iPhone o iPad.",
        fr="Sombre est le réglage par défaut. Système suit l’apparence de l’iPhone ou de l’iPad.",
        de="Dunkel ist die Standardeinstellung. System folgt dem Erscheinungsbild von iPhone oder iPad.",
        pt="Escuro é o padrão. Sistema segue a aparência do iPhone ou iPad.",
        nl="Donker is de standaard. Systeem volgt de weergave van iPhone of iPad.",
        ar="الداكن هو الافتراضي. النظام يتبع مظهر iPhone أو iPad.",
    )
    add(
        "App Color changes buttons, tints, and highlights. Backgrounds stay the same.",
        "App Color footer. Not a theme.",
        es="Color de la app cambia botones, matices y resaltes. Los fondos no cambian.",
        fr="Couleur de l’app change les boutons, les teintes et les surbrillances. Les fonds restent identiques.",
        de="App-Farbe ändert Tasten, Tönungen und Hervorhebungen. Hintergründe bleiben gleich.",
        pt="Cor do app altera botões, tons e destaques. Os fundos permanecem iguais.",
        nl="Appkleur verandert knoppen, tinten en accenten. Achtergronden blijven hetzelfde.",
        ar="لون التطبيق يغيّر الأزرار والصبغات والإبراز. الخلفيات تبقى كما هي.",
    )
    add(
        "App Icon is the Home Screen icon. Orange is the default. The Home Screen can also show a dark or tinted version.",
        "App Icon footer. Mentions system Light, Dark, and Tinted Home Screen icons.",
        es="El icono de la app es el de la pantalla de inicio. Naranja es el valor por defecto. La pantalla de inicio también puede mostrar una versión oscura o tintada.",
        fr="L’icône de l’app est celle de l’écran d’accueil. Orange est le réglage par défaut. L’écran d’accueil peut aussi afficher une version sombre ou teintée.",
        de="Das App-Symbol ist das auf dem Home-Bildschirm. Orange ist die Standardeinstellung. Der Home-Bildschirm kann auch eine dunkle oder getönte Version zeigen.",
        pt="O ícone do app é o da Tela de Início. Laranja é o padrão. A Tela de Início também pode mostrar uma versão escura ou com tom.",
        nl="Het app-icoon is het icoon op het beginscherm. Oranje is de standaard. Het beginscherm kan ook een donkere of getinte versie tonen.",
        ar="أيقونة التطبيق هي أيقونة الشاشة الرئيسية. البرتقالي هو الافتراضي. يمكن للشاشة الرئيسية أيضًا عرض نسخة داكنة أو ملونة.",
    )
    add(
        "%@ icon",
        "VoiceOver label for a Home Screen icon swatch. %@ is the colour name.",
        es="Icono %@",
        fr="Icône %@",
        de="%@-Symbol",
        pt="Ícone %@",
        nl="%@-icoon",
        ar="أيقونة %@",
    )
    add(
        "Couldn’t change the Home Screen icon. Try again.",
        "App Icon change failed.",
        es="No se pudo cambiar el icono de la pantalla de inicio. Inténtalo de nuevo.",
        fr="Impossible de changer l’icône de l’écran d’accueil. Réessayez.",
        de="Das Home-Bildschirm-Symbol konnte nicht geändert werden. Versuche es erneut.",
        pt="Não foi possível alterar o ícone da Tela de Início. Tente novamente.",
        nl="Het beginschermicoon kon niet worden gewijzigd. Probeer het opnieuw.",
        ar="تعذّر تغيير أيقونة الشاشة الرئيسية. حاول مرة أخرى.",
    )
    add(
        "Create a separate PIN and add harmless content to the decoy vault. It never shares files with the real vault.",
        "Decoy setup hint.",
        es="Crea un PIN distinto y añade contenido inofensivo a la bóveda señuelo. Nunca comparte archivos con la bóveda real.",
        fr="Créez un code distinct et ajoutez du contenu anodin au coffre leurre. Il ne partage jamais de fichiers avec le vrai coffre.",
        de="Lege eine eigene PIN fest und lege harmlose Inhalte in den Tarn-Tresor. Er teilt niemals Dateien mit dem echten Tresor.",
        pt="Crie um PIN separado e adicione conteúdo inofensivo ao cofre isca. Ele nunca compartilha arquivos com o cofre real.",
        nl="Maak een aparte pincode en voeg onschuldige inhoud toe aan de lokkluis. Die deelt nooit bestanden met de echte kluis.",
        ar="أنشئ رمزًا منفصلًا وأضف محتوى غير حساس إلى الخزنة التمويهية. لا تشارك الملفات أبدًا مع الخزنة الحقيقية.",
    )
    add("Decoy Vault", "Optional duress vault.", es="Bóveda señuelo", fr="Coffre leurre", de="Tarn-Tresor", pt="Cofre isca", nl="Lokkluis", ar="الخزنة التمويهية")
    add("Real Vault", "The primary vault.", es="Bóveda real", fr="Vrai coffre", de="Echter Tresor", pt="Cofre real", nl="Echte kluis", ar="الخزنة الحقيقية")
    add(
        "Optional duress mode. Set up and manage it only from the real vault. The decoy is disabled until you enable it.",
        "Decoy Vault footer.",
        es="Modo de coacción opcional. Configúralo y gestiónalo solo desde la bóveda real. El señuelo está desactivado hasta que lo actives.",
        fr="Mode de contrainte facultatif. Configurez-le et gérez-le uniquement depuis le vrai coffre. Le leurre reste désactivé tant que vous ne l’activez pas.",
        de="Optionaler Zwangsmodus. Richte ihn nur vom echten Tresor aus ein. Die Tarnung bleibt aus, bis du sie einschaltest.",
        pt="Modo de coação opcional. Configure e gerencie somente a partir do cofre real. A isca fica desativada até você ativá-la.",
        nl="Optionele dwangmodus. Stel hem alleen in vanuit de echte kluis. De lokkluis blijft uit tot je hem aanzet.",
        ar="وضع إكراه اختياري. اضبطه وأدره من الخزنة الحقيقية فقط. التمويه يبقى متوقفًا إلى أن تفعّله.",
    )
    add(
        "Panic Mode works while Memory is open. It locks the vault and shows the calculator decoy. Testing locks the vault without opening another app.",
        "Disguise: Memory is the hidden vault. Calculator decoy is the Calc facade.",
        es="El modo pánico funciona mientras Memoria está abierta. Bloquea la bóveda y muestra la calculadora señuelo. La prueba bloquea la bóveda sin abrir otra app.",
        fr="Le mode panique fonctionne lorsque Mémoire est ouverte. Il verrouille le coffre et affiche le leurre calculatrice. Le test verrouille le coffre sans ouvrir une autre app.",
        de="Der Panikmodus wirkt, solange Speicher geöffnet ist. Er sperrt den Tresor und zeigt die Taschenrechner-Tarnung. Ein Test sperrt den Tresor, ohne eine andere App zu öffnen.",
        pt="O modo pânico funciona enquanto a Memória está aberta. Ele bloqueia o cofre e mostra a calculadora disfarce. O teste bloqueia o cofre sem abrir outro app.",
        nl="Paniekmodus werkt terwijl Geheugen open is. Het vergrendelt de kluis en toont de rekenmachine als dekmantel. Testen vergrendelt de kluis zonder een andere app te openen.",
        ar="يعمل وضع الذعر بينما الذاكرة مفتوحة. يقفل الخزنة ويُظهر الآلة الحاسبة التمويهية. الاختبار يقفل الخزنة دون فتح تطبيق آخر.",
    )
    add(
        "Photo duration controls how long each image remains visible. Video speed changes playback rate.",
        "Slideshows footer.",
        es="La duración de las fotos controla cuánto tiempo permanece visible cada imagen. La velocidad de vídeo cambia la reproducción.",
        fr="La durée des photos définit combien de temps chaque image reste visible. La vitesse vidéo change le débit de lecture.",
        de="Die Fotodauer bestimmt, wie lange jedes Bild sichtbar bleibt. Die Videogeschwindigkeit ändert die Wiedergabe.",
        pt="A duração das fotos controla quanto tempo cada imagem permanece visível. A velocidade do vídeo altera a reprodução.",
        nl="Fotoduur bepaalt hoe lang elke afbeelding zichtbaar blijft. Videosnelheid verandert het afspeeltempo.",
        ar="مدة الصورة تتحكم في بقاء كل صورة ظاهرة. سرعة الفيديو تغيّر معدل التشغيل.",
    )
    add(
        "Copied vault images are cleared from the pasteboard after this delay, and always when Memory locks.",
        "Disguise: Memory is the hidden vault.",
        es="Las imágenes copiadas de la bóveda se borran del portapapeles tras este retraso, y siempre cuando se bloquea Memoria.",
        fr="Les images copiées du coffre sont effacées du presse-papiers après ce délai, et toujours lorsque Mémoire se verrouille.",
        de="Kopierte Tresor-Bilder werden nach dieser Verzögerung aus der Zwischenablage gelöscht, und immer wenn Speicher gesperrt wird.",
        pt="Imagens copiadas do cofre são limpas da área de transferência após este atraso, e sempre quando a Memória é bloqueada.",
        nl="Gekopieerde kluisfoto’s verdwijnen na deze vertraging van het klembord, en altijd wanneer Geheugen vergrendelt.",
        ar="تُمسح صور الخزنة المنسوخة من الحافظة بعد هذا التأخير، ودائمًا عند قفل الذاكرة.",
    )
    add("Screen Capture Protection", "Security toggle.", es="Protección frente a capturas", fr="Protection contre la capture d’écran", de="Schutz vor Bildschirmaufnahme", pt="Proteção contra captura de tela", nl="Bescherming tegen schermopname", ar="حماية التقاط الشاشة")
    add("Video Player", "Settings section for video output.", es="Reproductor de vídeo", fr="Lecteur vidéo", de="Videoplayer", pt="Reprodutor de vídeo", nl="Videospeler", ar="مشغّل الفيديو")
    add("Picture in Picture", "Video player toggle and button.", es="Imagen en imagen", fr="Image dans l’image", de="Bild-in-Bild", pt="Imagem em imagem", nl="Beeld in beeld", ar="صورة داخل صورة")
    add("Automatic Picture in Picture", "Starts Picture in Picture when leaving the app.", es="Imagen en imagen automática", fr="Image dans l’image automatique", de="Automatisches Bild-in-Bild", pt="Imagem em imagem automática", nl="Automatisch beeld in beeld", ar="صورة داخل صورة تلقائية")
    add("AirPlay", "Video player AirPlay toggle and button.", es="AirPlay", fr="AirPlay", de="AirPlay", pt="AirPlay", nl="AirPlay", ar="AirPlay")
    add(
        "All stay off until you turn them on. Picture in Picture plays the current video in a floating window from the button in the player. Automatic Picture in Picture also starts that window when you leave the app. AirPlay sends the video to another device. That video is no longer hidden from screenshots. Locking Memory stops it.",
        "Video player settings footer. Memory is the hidden vault.",
        es="Todos permanecen desactivados hasta que los actives. Imagen en imagen reproduce el vídeo actual en una ventana flotante desde el botón del reproductor. Imagen en imagen automática también abre esa ventana al salir de la app. AirPlay envía el vídeo a otro dispositivo. Ese vídeo ya no se oculta en las capturas. Al bloquear Memoria se detiene.",
        fr="Tous restent désactivés tant que vous ne les activez pas. Image dans l’image lit la vidéo en cours dans une fenêtre flottante depuis le bouton du lecteur. Image dans l’image automatique ouvre aussi cette fenêtre lorsque vous quittez l’app. AirPlay envoie la vidéo vers un autre appareil. Cette vidéo n’est plus masquée dans les captures d’écran. Verrouiller Mémoire l’arrête.",
        de="Alle bleiben aus, bis du sie einschaltest. Bild-in-Bild spielt das aktuelle Video in einem schwebenden Fenster über die Taste im Player. Automatisches Bild-in-Bild startet dieses Fenster auch, wenn du die App verlässt. AirPlay sendet das Video an ein anderes Gerät. Dieses Video wird in Screenshots nicht mehr ausgeblendet. Beim Sperren von Speicher stoppt die Wiedergabe.",
        pt="Todos ficam desativados até você ativá-los. Imagem em imagem reproduz o vídeo atual em uma janela flutuante pelo botão no reprodutor. Imagem em imagem automática também abre essa janela quando você sai do app. O AirPlay envia o vídeo para outro dispositivo. Esse vídeo deixa de ficar oculto nas capturas de tela. Bloquear a Memória interrompe a reprodução.",
        nl="Alles blijft uit tot je het inschakelt. Beeld in beeld speelt de huidige video af in een zwevend venster via de knop in de speler. Automatisch beeld in beeld start dat venster ook wanneer je de app verlaat. AirPlay stuurt de video naar een ander apparaat. Die video wordt niet meer verborgen op schermafbeeldingen. Geheugen vergrendelen stopt het afspelen.",
        ar="تبقى كلها متوقفة حتى تفعّلها. تعرض صورة داخل صورة الفيديو الحالي في نافذة عائمة من الزر في المشغّل. وتبدأ صورة داخل صورة التلقائية تلك النافذة أيضًا عند مغادرة التطبيق. يرسل AirPlay الفيديو إلى جهاز آخر. لم يعد هذا الفيديو مخفيًا في لقطات الشاشة. قفل الذاكرة يوقفه.",
    )
    add("Change Code", "Opens the code-change sheet.", es="Cambiar código", fr="Modifier le code", de="Code ändern", pt="Alterar código", nl="Wijzig code", ar="تغيير الرمز")
    add("Auto-lock", "Idle lock picker.", es="Bloqueo automático", fr="Verrouillage auto", de="Autom. Sperre", pt="Bloqueio automático", nl="Automatisch vergrendelen", ar="قفل تلقائي")
    add("Scientific Mode", "Calculator scientific keypad.", es="Modo científico", fr="Mode scientifique", de="Wissenschaftlicher Modus", pt="Modo científico", nl="Wetenschappelijke modus", ar="الوضع العلمي")
    add("Enable Decoy Vault", "Turns on the duress vault.", es="Activar bóveda señuelo", fr="Activer le coffre leurre", de="Tarn-Tresor aktivieren", pt="Ativar cofre isca", nl="Lokkluis inschakelen", ar="تفعيل الخزنة التمويهية")
    add("Change Decoy Code", "Updates the decoy code.", es="Cambiar código señuelo", fr="Modifier le code leurre", de="Tarn-Code ändern", pt="Alterar código da isca", nl="Wijzig lokcode", ar="تغيير رمز التمويه")
    add("Erase All Decoy Vault Content", "Wipes the decoy vault.", es="Borrar todo el contenido de la bóveda señuelo", fr="Effacer tout le contenu du coffre leurre", de="Gesamten Inhalt des Tarn-Tresors löschen", pt="Apagar todo o conteúdo do cofre isca", nl="Alle inhoud van de lokkluis wissen", ar="محو كل محتوى الخزنة التمويهية")
    add("Enable Panic Mode", "Turns on panic.", es="Activar modo pánico", fr="Activer le mode panique", de="Panikmodus aktivieren", pt="Ativar modo pânico", nl="Paniekmodus inschakelen", ar="تفعيل وضع الذعر")
    add("Triggers", "Panic trigger list.", es="Activadores", fr="Déclencheurs", de="Auslöser", pt="Gatilhos", nl="Triggers", ar="المحفّزات")
    add("After panic", "Destination picker.", es="Después del pánico", fr="Après la panique", de="Nach der Panik", pt="Após o pânico", nl="Na paniek", ar="بعد الذعر")
    add("Test Panic Mode", "Locks without opening another app.", es="Probar modo pánico", fr="Tester le mode panique", de="Panikmodus testen", pt="Testar modo pânico", nl="Paniekmodus testen", ar="اختبار وضع الذعر")
    add("Photo duration", "Slideshow photo timing.", es="Duración de las fotos", fr="Durée des photos", de="Fotodauer", pt="Duração das fotos", nl="Fotoduur", ar="مدة الصورة")
    add("Video speed", "Slideshow playback rate.", es="Velocidad de vídeo", fr="Vitesse vidéo", de="Videogeschwindigkeit", pt="Velocidade do vídeo", nl="Videosnelheid", ar="سرعة الفيديو")
    add("Clear after", "Clipboard TTL picker.", es="Borrar después de", fr="Effacer après", de="Löschen nach", pt="Limpar após", nl="Wis na", ar="المسح بعد")
    add("Clipboard", "Settings section.", es="Portapapeles", fr="Presse-papiers", de="Zwischenablage", pt="Área de transferência", nl="Klembord", ar="الحافظة")
    add("Slideshows", "Settings section.", es="Pase de diapositivas", fr="Diaporamas", de="Diaschauen", pt="Apresentações", nl="Diavoorstellingen", ar="العروض")
    add("Slideshow", "In-slideshow settings header.", es="Pase de diapositivas", fr="Diaporama", de="Diaschau", pt="Apresentação", nl="Diavoorstelling", ar="العرض")
    add("Slideshow Settings", "Sheet title.", es="Ajustes del pase", fr="Réglages du diaporama", de="Diaschau-Einstellungen", pt="Ajustes da apresentação", nl="Diavoorstelling-instellingen", ar="إعدادات العرض")
    add("Danger Zone", "Destructive settings header.", es="Zona de peligro", fr="Zone de danger", de="Gefahrenzone", pt="Zona de perigo", nl="Gevarenzone", ar="منطقة الخطر")
    add("Current code", "Change-code field.", es="Código actual", fr="Code actuel", de="Aktueller Code", pt="Código atual", nl="Huidige code", ar="الرمز الحالي")
    add("New code", "Change-code field.", es="Código nuevo", fr="Nouveau code", de="Neuer Code", pt="Novo código", nl="Nieuwe code", ar="الرمز الجديد")
    add("Confirm new code", "Change-code field.", es="Confirmar código nuevo", fr="Confirmer le nouveau code", de="Neuen Code bestätigen", pt="Confirmar novo código", nl="Bevestig nieuwe code", ar="تأكيد الرمز الجديد")
    add("Current decoy code", "Decoy sheet field.", es="Código señuelo actual", fr="Code leurre actuel", de="Aktueller Tarn-Code", pt="Código atual da isca", nl="Huidige lokcode", ar="رمز التمويه الحالي")
    add("New decoy code", "Decoy sheet field.", es="Código señuelo nuevo", fr="Nouveau code leurre", de="Neuer Tarn-Code", pt="Novo código da isca", nl="Nieuwe lokcode", ar="رمز التمويه الجديد")
    add("Set Up Decoy Vault", "Decoy sheet title.", es="Configurar bóveda señuelo", fr="Configurer le coffre leurre", de="Tarn-Tresor einrichten", pt="Configurar cofre isca", nl="Lokkluis instellen", ar="إعداد الخزنة التمويهية")
    add(
        "Use a code that is different from the real vault code. At least 8 characters.",
        "Decoy sheet footer.",
        es="Usa un código distinto al de la bóveda real. Al menos 8 caracteres.",
        fr="Utilisez un code différent de celui du vrai coffre. Au moins 8 caractères.",
        de="Verwende einen anderen Code als den des echten Tresors. Mindestens 8 Zeichen.",
        pt="Use um código diferente do cofre real. Pelo menos 8 caracteres.",
        nl="Gebruik een andere code dan die van de echte kluis. Minimaal 8 tekens.",
        ar="استخدم رمزًا مختلفًا عن رمز الخزنة الحقيقية. ٨ أحرف على الأقل.",
    )
    add(
        "Choose at least one. Tap the info button beside a trigger to see the required motion.",
        "Panic Triggers footer.",
        es="Elige al menos uno. Toca el botón de información junto a un activador para ver el movimiento necesario.",
        fr="Choisissez-en au moins un. Touchez le bouton d’infos à côté d’un déclencheur pour voir le mouvement requis.",
        de="Wähle mindestens einen. Tippe neben einem Auslöser auf Info, um die erforderliche Bewegung zu sehen.",
        pt="Escolha pelo menos um. Toque no botão de informações ao lado de um gatilho para ver o movimento necessário.",
        nl="Kies er minstens één. Tik op de infoknop naast een trigger om de vereiste beweging te zien.",
        ar="اختر واحدًا على الأقل. اضغط زر المعلومات بجانب المحفّز لمعرفة الحركة المطلوبة.",
    )
    add("How to use", "Panic instruction sheet title.", es="Cómo usarlo", fr="Comment l’utiliser", de="So geht’s", pt="Como usar", nl="Hoe te gebruiken", ar="كيفية الاستخدام")
    add("How to use %@", "VoiceOver label for a panic trigger info button.", es="Cómo usar %@", fr="Comment utiliser %@", de="So verwendest du %@", pt="Como usar %@", nl="Hoe gebruik je %@", ar="كيفية استخدام %@")
    add("This cannot be undone.", "Destructive confirmation.", es="Esto no se puede deshacer.", fr="Cette action est irréversible.", de="Das kann nicht rückgängig gemacht werden.", pt="Isso não pode ser desfeito.", nl="Dit kan niet ongedaan worden gemaakt.", ar="لا يمكن التراجع عن هذا.")
    add("Erase decoy vault?", "Decoy wipe title.", es="¿Borrar la bóveda señuelo?", fr="Effacer le coffre leurre ?", de="Tarn-Tresor löschen?", pt="Apagar o cofre isca?", nl="Lokkluis wissen?", ar="محو الخزنة التمويهية؟")
    add("Erase Decoy", "Decoy wipe confirm.", es="Borrar señuelo", fr="Effacer le leurre", de="Tarnung löschen", pt="Apagar isca", nl="Wis lokkluis", ar="محو التمويه")
    add(
        "This permanently deletes all content stored in the decoy vault.",
        "Decoy wipe body.",
        es="Esto elimina de forma permanente todo el contenido de la bóveda señuelo.",
        fr="Cela supprime définitivement tout le contenu du coffre leurre.",
        de="Dadurch wird der gesamte Inhalt des Tarn-Tresors unwiderruflich gelöscht.",
        pt="Isso apaga permanentemente todo o conteúdo do cofre isca.",
        nl="Dit verwijdert blijvend alle inhoud van de lokkluis.",
        ar="يحذف هذا نهائيًا كل المحتوى المخزَّن في الخزنة التمويهية.",
    )
    add("The real vault is not affected.", "Decoy wipe reassurance.", es="La bóveda real no se ve afectada.", fr="Le vrai coffre n’est pas concerné.", de="Der echte Tresor bleibt unberührt.", pt="O cofre real não é afetado.", nl="De echte kluis blijft onaangetast.", ar="الخزنة الحقيقية لا تتأثر.")
    add("Erase %@?", "Wipe title. %@ is Real Vault or Decoy Vault.", es="¿Borrar %@?", fr="Effacer %@ ?", de="%@ löschen?", pt="Apagar %@?", nl="%@ wissen?", ar="محو %@؟")
    add("Erase All %@ Content", "Wipe button. %@ is Real Vault or Decoy Vault.", es="Borrar todo el contenido de %@", fr="Effacer tout le contenu de %@", de="Gesamten Inhalt von %@ löschen", pt="Apagar todo o conteúdo de %@", nl="Alle inhoud van %@ wissen", ar="محو كل محتوى %@")
    add(
        "This permanently deletes all encrypted items in the %@.",
        "Wipe body. %@ is real vault or decoy vault.",
        es="Esto elimina de forma permanente todos los elementos cifrados de %@.",
        fr="Cela supprime définitivement tous les éléments chiffrés du %@.",
        de="Dadurch werden alle verschlüsselten Elemente in %@ unwiderruflich gelöscht.",
        pt="Isso apaga permanentemente todos os itens criptografados em %@.",
        nl="Dit verwijdert blijvend alle versleutelde items in de %@.",
        ar="يحذف هذا نهائيًا كل العناصر المشفّرة في %@.",
    )
    add(
        "Erasing the %@ permanently deletes every encrypted photo, video, and file in the %@ vault. \n\nThis action cannot be undone.",
        "Danger Zone body. Both placeholders are real vault or decoy vault.",
        es="Borrar %@ elimina de forma permanente todas las fotos, vídeos y archivos cifrados de la bóveda %@. \n\nEsta acción no se puede deshacer.",
        fr="Effacer %@ supprime définitivement toutes les photos, vidéos et fichiers chiffrés du coffre %@. \n\nCette action est irréversible.",
        de="Das Löschen von %@ entfernt unwiderruflich jedes verschlüsselte Foto, Video und jede Datei im Tresor %@. \n\nDas kann nicht rückgängig gemacht werden.",
        pt="Apagar %@ exclui permanentemente todas as fotos, vídeos e arquivos criptografados do cofre %@. \n\nEsta ação não pode ser desfeita.",
        nl="Het wissen van %@ verwijdert blijvend elke versleutelde foto, video en elk bestand in de %@-kluis. \n\nDit kan niet ongedaan worden gemaakt.",
        ar="محو %@ يحذف نهائيًا كل صورة وفيديو وملف مشفّر في خزنة %@. \n\nلا يمكن التراجع عن هذا الإجراء.",
    )
    add("Could not save slideshow settings: %@", "Settings save failure.", es="No se han podido guardar los ajustes del pase: %@", fr="Impossible d’enregistrer les réglages du diaporama : %@", de="Diaschau-Einstellungen konnten nicht gesichert werden: %@", pt="Não foi possível salvar os ajustes da apresentação: %@", nl="Diavoorstelling-instellingen konden niet worden bewaard: %@", ar="تعذّر حفظ إعدادات العرض: %@")
    add("Clipboard auto-clear off. Copies still clear when Memory locks.", "Disguise: Memory is the hidden vault.", es="Borrado automático del portapapeles desactivado. Las copias se borran igualmente al bloquear Memoria.", fr="Effacement automatique du presse-papiers désactivé. Les copies sont tout de même effacées lorsque Mémoire se verrouille.", de="Autom. Löschen der Zwischenablage aus. Kopien werden trotzdem gelöscht, wenn Speicher gesperrt wird.", pt="Limpeza automática da área de transferência desativada. As cópias ainda são limpas quando a Memória é bloqueada.", nl="Automatisch wissen van het klembord staat uit. Kopieën verdwijnen nog steeds wanneer Geheugen vergrendelt.", ar="المسح التلقائي للحافظة متوقف. تُمسح النسخ عند قفل الذاكرة.")
    add("Clipboard will clear after %@.", "Clipboard TTL confirmation. %@ is a duration label.", es="El portapapeles se borrará después de %@.", fr="Le presse-papiers s’effacera après %@.", de="Die Zwischenablage wird nach %@ gelöscht.", pt="A área de transferência será limpa após %@.", nl="Het klembord wordt na %@ gewist.", ar="ستُمسح الحافظة بعد %@.")
    add("Could not save clipboard settings: %@", "Settings save failure.", es="No se han podido guardar los ajustes del portapapeles: %@", fr="Impossible d’enregistrer les réglages du presse-papiers : %@", de="Zwischenablage-Einstellungen konnten nicht gesichert werden: %@", pt="Não foi possível salvar os ajustes da área de transferência: %@", nl="Klembordinstellingen konden niet worden bewaard: %@", ar="تعذّر حفظ إعدادات الحافظة: %@")
    add("Screen capture protection enabled.", "Toggle confirmation.", es="Protección frente a capturas activada.", fr="Protection contre la capture d’écran activée.", de="Schutz vor Bildschirmaufnahme aktiviert.", pt="Proteção contra captura de tela ativada.", nl="Bescherming tegen schermopname ingeschakeld.", ar="حماية التقاط الشاشة مفعّلة.")
    add("Screen capture protection disabled.", "Toggle confirmation.", es="Protección frente a capturas desactivada.", fr="Protection contre la capture d’écran désactivée.", de="Schutz vor Bildschirmaufnahme deaktiviert.", pt="Proteção contra captura de tela desativada.", nl="Bescherming tegen schermopname uitgeschakeld.", ar="حماية التقاط الشاشة متوقفة.")
    add("Could not save screen capture protection: %@", "Settings save failure.", es="No se ha podido guardar la protección frente a capturas: %@", fr="Impossible d’enregistrer la protection contre la capture d’écran : %@", de="Schutz vor Bildschirmaufnahme konnte nicht gesichert werden: %@", pt="Não foi possível salvar a proteção contra captura de tela: %@", nl="Bescherming tegen schermopname kon niet worden bewaard: %@", ar="تعذّر حفظ حماية التقاط الشاشة: %@")
    add("Could not save video player settings: %@", "Settings save failure.", es="No se han podido guardar los ajustes del reproductor de vídeo: %@", fr="Impossible d’enregistrer les réglages du lecteur vidéo : %@", de="Videoplayer-Einstellungen konnten nicht gesichert werden: %@", pt="Não foi possível salvar os ajustes do reprodutor de vídeo: %@", nl="Videospeler-instellingen konden niet worden bewaard: %@", ar="تعذّر حفظ إعدادات مشغّل الفيديو: %@")
    add("Could not save panic settings: %@", "Settings save failure.", es="No se han podido guardar los ajustes de pánico: %@", fr="Impossible d’enregistrer les réglages du mode panique : %@", de="Panik-Einstellungen konnten nicht gesichert werden: %@", pt="Não foi possível salvar os ajustes do modo pânico: %@", nl="Paniekinstellingen konden niet worden bewaard: %@", ar="تعذّر حفظ إعدادات الذعر: %@")
    add("Could not save calculator settings: %@", "Settings save failure.", es="No se han podido guardar los ajustes de la calculadora: %@", fr="Impossible d’enregistrer les réglages de la calculatrice : %@", de="Taschenrechner-Einstellungen konnten nicht gesichert werden: %@", pt="Não foi possível salvar os ajustes da calculadora: %@", nl="Rekenmachine-instellingen konden niet worden bewaard: %@", ar="تعذّر حفظ إعدادات الآلة الحاسبة: %@")
    add("Could not save calculator settings.", "Settings save failure without detail.", es="No se han podido guardar los ajustes de la calculadora.", fr="Impossible d’enregistrer les réglages de la calculatrice.", de="Taschenrechner-Einstellungen konnten nicht gesichert werden.", pt="Não foi possível salvar os ajustes da calculadora.", nl="Rekenmachine-instellingen konden niet worden bewaard.", ar="تعذّر حفظ إعدادات الآلة الحاسبة.")
    add("Could not save auto-lock settings: %@", "Settings save failure.", es="No se han podido guardar los ajustes de bloqueo automático: %@", fr="Impossible d’enregistrer les réglages du verrouillage auto : %@", de="Autom.-Sperre-Einstellungen konnten nicht gesichert werden: %@", pt="Não foi possível salvar os ajustes de bloqueio automático: %@", nl="Instellingen voor automatisch vergrendelen konden niet worden bewaard: %@", ar="تعذّر حفظ إعدادات القفل التلقائي: %@")
    add("Could not save auto-lock settings.", "Settings save failure without detail.", es="No se han podido guardar los ajustes de bloqueo automático.", fr="Impossible d’enregistrer les réglages du verrouillage auto.", de="Autom.-Sperre-Einstellungen konnten nicht gesichert werden.", pt="Não foi possível salvar os ajustes de bloqueio automático.", nl="Instellingen voor automatisch vergrendelen konden niet worden bewaard.", ar="تعذّر حفظ إعدادات القفل التلقائي.")
    add("Code updated.", "Password change success.", es="Código actualizado.", fr="Code mis à jour.", de="Code aktualisiert.", pt="Código atualizado.", nl="Code bijgewerkt.", ar="تم تحديث الرمز.")
    add("Decoy vault erased.", "Decoy wipe success.", es="Bóveda señuelo borrada.", fr="Coffre leurre effacé.", de="Tarn-Tresor gelöscht.", pt="Cofre isca apagado.", nl="Lokkluis gewist.", ar="تم محو الخزنة التمويهية.")
    add("Decoy vault enabled.", "Decoy toggle on.", es="Bóveda señuelo activada.", fr="Coffre leurre activé.", de="Tarn-Tresor aktiviert.", pt="Cofre isca ativado.", nl="Lokkluis ingeschakeld.", ar="تم تفعيل الخزنة التمويهية.")
    add("Decoy vault disabled.", "Decoy toggle off.", es="Bóveda señuelo desactivada.", fr="Coffre leurre désactivé.", de="Tarn-Tresor deaktiviert.", pt="Cofre isca desativado.", nl="Lokkluis uitgeschakeld.", ar="تم إيقاف الخزنة التمويهية.")
    add("%@ enabled.", "Biometric toggle on. %@ is Face ID or similar.", es="%@ activado.", fr="%@ activé.", de="%@ aktiviert.", pt="%@ ativado.", nl="%@ ingeschakeld.", ar="تم تفعيل %@.")
    add("%@ disabled.", "Biometric toggle off.", es="%@ desactivado.", fr="%@ désactivé.", de="%@ deaktiviert.", pt="%@ desativado.", nl="%@ uitgeschakeld.", ar="تم إيقاف %@.")
    add(
        "How long each photo stays on screen. Applies to the current photo too.",
        "In-slideshow photo footer.",
        es="Cuánto tiempo permanece cada foto en pantalla. También se aplica a la foto actual.",
        fr="Durée d’affichage de chaque photo. S’applique aussi à la photo en cours.",
        de="Wie lange jedes Foto sichtbar bleibt. Gilt auch für das aktuelle Foto.",
        pt="Quanto tempo cada foto permanece na tela. Vale também para a foto atual.",
        nl="Hoe lang elke foto in beeld blijft. Geldt ook voor de huidige foto.",
        ar="مدة بقاء كل صورة على الشاشة. ينطبق أيضًا على الصورة الحالية.",
    )
    add(
        "Playback rate for each video in the slideshow.",
        "In-slideshow video footer.",
        es="Velocidad de reproducción de cada vídeo del pase.",
        fr="Vitesse de lecture de chaque vidéo du diaporama.",
        de="Wiedergabegeschwindigkeit jedes Videos in der Diaschau.",
        pt="Velocidade de reprodução de cada vídeo da apresentação.",
        nl="Afspeelsnelheid van elke video in de diavoorstelling.",
        ar="معدل تشغيل كل فيديو في العرض.",
    )


def panic() -> None:
    add("Shake", "Panic trigger.", es="Agitar", fr="Secouer", de="Schütteln", pt="Sacudir", nl="Schudden", ar="هزّ الجهاز")
    add("Face-down hold", "Panic trigger.", es="Mantener boca abajo", fr="Face vers le bas", de="Display nach unten halten", pt="Manter virado para baixo", nl="Scherm naar beneden houden", ar="الإبقاء والوجه للأسفل")
    add("Flick", "Panic trigger.", es="Latigazo", fr="Coup sec", de="Kurzer Ruck", pt="Estalo", nl="Korte ruk", ar="نفضة سريعة")
    add("Face-down and back", "Panic trigger.", es="Boca abajo y de vuelta", fr="Face vers le bas puis vers le haut", de="Display nach unten und zurück", pt="Virar para baixo e de volta", nl="Scherm omlaag en terug", ar="الوجه للأسفل ثم للأعلى")
    add("Calculator decoy", "Panic destination. Calc facade.", es="Calculadora señuelo", fr="Leurre calculatrice", de="Taschenrechner-Tarnung", pt="Calculadora disfarce", nl="Rekenmachine als dekmantel", ar="الآلة الحاسبة التمويهية")
    add("Safari / browser", "Panic destination.", es="Safari / navegador", fr="Safari / navigateur", de="Safari / Browser", pt="Safari / navegador", nl="Safari / browser", ar="Safari / المتصفح")
    add("Maps", "Panic destination.", es="Mapas", fr="Plans", de="Karten", pt="Mapas", nl="Kaarten", ar="الخرائط")
    add("Music", "Panic destination.", es="Música", fr="Musique", de="Musik", pt="Música", nl="Muziek", ar="الموسيقى")
    add("Weather", "Panic destination.", es="Tiempo", fr="Météo", de="Wetter", pt="Clima", nl="Weer", ar="الطقس")
    add("Panic Mode", "Feature name; keep Panic recognizable.", es="Modo pánico", fr="Mode panique", de="Panikmodus", pt="Modo pânico", nl="Paniekmodus", ar="وضع الذعر")
    add("Panic Triggers", "Trigger list title.", es="Activadores de pánico", fr="Déclencheurs de panique", de="Panikauslöser", pt="Gatilhos de pânico", nl="Paniektriggers", ar="محفّزات الذعر")
    add(
        "Give the device a firm shake while Memory is open.",
        "Disguise: Memory is the hidden vault.",
        es="Agita el dispositivo con firmeza mientras Memoria está abierta.",
        fr="Secouez fermement l’appareil lorsque Mémoire est ouverte.",
        de="Schüttle das Gerät kräftig, solange Speicher geöffnet ist.",
        pt="Sacuda o dispositivo com firmeza enquanto a Memória estiver aberta.",
        nl="Schud het apparaat stevig terwijl Geheugen open is.",
        ar="هزّ الجهاز بقوة بينما الذاكرة مفتوحة.",
    )
    add(
        "Place the screen face-down and keep it there for about 1.5 seconds.",
        "Face-down hold instruction.",
        es="Pon la pantalla boca abajo y manténla así unos 1,5 segundos.",
        fr="Placez l’écran face contre le support et gardez-le ainsi environ 1,5 seconde.",
        de="Lege das Display nach unten und halte es etwa 1,5 Sekunden so.",
        pt="Vire a tela para baixo e mantenha-a assim por cerca de 1,5 segundo.",
        nl="Leg het scherm naar beneden en houd het ongeveer 1,5 seconde zo.",
        ar="ضع الشاشة للأسفل وأبقها كذلك نحو ١٫٥ ثانية.",
    )
    add(
        "Make one sharp, forceful flick of the device.",
        "Flick instruction.",
        es="Da un latigazo seco y enérgico al dispositivo.",
        fr="Donnez un coup sec et franc à l’appareil.",
        de="Gib dem Gerät einen kurzen, kräftigen Ruck.",
        pt="Dê um estalo seco e firme no dispositivo.",
        nl="Geef het apparaat één korte, krachtige ruk.",
        ar="انفض الجهاز نفضة واحدة حادة وقوية.",
    )
    add(
        "Turn the screen face-down, then face-up again within about 1.25 seconds.",
        "Flip instruction.",
        es="Gira la pantalla boca abajo y luego boca arriba en unos 1,25 segundos.",
        fr="Tournez l’écran face vers le bas, puis face vers le haut en environ 1,25 seconde.",
        de="Drehe das Display nach unten und innerhalb von etwa 1,25 Sekunden wieder nach oben.",
        pt="Vire a tela para baixo e depois para cima em cerca de 1,25 segundo.",
        nl="Draai het scherm naar beneden en binnen ongeveer 1,25 seconde weer omhoog.",
        ar="اقلب الشاشة للأسفل ثم للأعلى خلال نحو ١٫٢٥ ثانية.",
    )


def errors() -> None:
    add("Could not derive encryption key.", "SecurityError.keyDerivationFailed", es="No se ha podido derivar la clave de cifrado.", fr="Impossible de dériver la clé de chiffrement.", de="Ableitung des Verschlüsselungsschlüssels fehlgeschlagen.", pt="Não foi possível derivar a chave de criptografia.", nl="Versleutelingscode kon niet worden afgeleid.", ar="تعذّر اشتقاق مفتاح التشفير.")
    add("Use at least 8 characters for your code.", "SecurityError.passwordTooShort", es="Usa al menos 8 caracteres para el código.", fr="Utilisez au moins 8 caractères pour votre code.", de="Verwende mindestens 8 Zeichen für deinen Code.", pt="Use pelo menos 8 caracteres no código.", nl="Gebruik minstens 8 tekens voor je code.", ar="استخدم ٨ أحرف على الأقل في الرمز.")
    add("Encryption failed.", "SecurityError.encryptionFailed", es="El cifrado ha fallado.", fr="Le chiffrement a échoué.", de="Verschlüsselung fehlgeschlagen.", pt="A criptografia falhou.", nl="Versleutelen is mislukt.", ar="فشل التشفير.")
    add("Decryption failed.", "SecurityError.decryptionFailed", es="El descifrado ha fallado.", fr="Le déchiffrement a échoué.", de="Entschlüsselung fehlgeschlagen.", pt="A descriptografia falhou.", nl="Ontcijferen is mislukt.", ar="فشل فك التشفير.")
    add("Incorrect password.", "SecurityError.invalidPassword", es="Contraseña incorrecta.", fr="Mot de passe incorrect.", de="Falsches Passwort.", pt="Senha incorreta.", nl="Onjuist wachtwoord.", ar="كلمة السر غير صحيحة.")
    add("The decoy code must be different from the real vault code.", "SecurityError.decoyPasswordMatchesPrimary", es="El código señuelo debe ser distinto del código de la bóveda real.", fr="Le code leurre doit être différent de celui du vrai coffre.", de="Der Tarn-Code muss sich vom Code des echten Tresors unterscheiden.", pt="O código da isca deve ser diferente do código do cofre real.", nl="De lokcode moet anders zijn dan de code van de echte kluis.", ar="يجب أن يختلف رمز التمويه عن رمز الخزنة الحقيقية.")
    add("Keychain error (%lld).", "SecurityError.keychain. Status is an integer.", es="Error del llavero (%lld).", fr="Erreur du trousseau (%lld).", de="Schlüsselbundfehler (%lld).", pt="Erro do Porta-chaves (%lld).", nl="Sleutelhangerfout (%lld).", ar="خطأ في سلسلة المفاتيح (%lld).")
    add("Vault is not set up.", "SecurityError.notSetup", es="La bóveda no está configurada.", fr="Le coffre n’est pas configuré.", de="Der Tresor ist nicht eingerichtet.", pt="O cofre não está configurado.", nl="De kluis is niet ingesteld.", ar="الخزنة غير مُعدَّة.")
    add("Vault is already set up.", "SecurityError.alreadySetup", es="La bóveda ya está configurada.", fr="Le coffre est déjà configuré.", de="Der Tresor ist bereits eingerichtet.", pt="O cofre já está configurado.", nl="De kluis is al ingesteld.", ar="الخزنة مُعدَّة مسبقًا.")
    add("Biometrics unavailable.", "SecurityError.biometricsUnavailable", es="La biometría no está disponible.", fr="Biométrie indisponible.", de="Biometrie nicht verfügbar.", pt="Biometria indisponível.", nl="Biometrie niet beschikbaar.", ar="المقاييس الحيوية غير متاحة.")
    add("Biometrics not enabled.", "SecurityError.biometricsNotEnabled", es="La biometría no está activada.", fr="Biométrie non activée.", de="Biometrie nicht aktiviert.", pt="Biometria não ativada.", nl="Biometrie niet ingeschakeld.", ar="المقاييس الحيوية غير مفعّلة.")
    add("Biometric unlock was cancelled.", "SecurityError.biometricsCancelled", es="Se ha cancelado el desbloqueo biométrico.", fr="Le déverrouillage biométrique a été annulé.", de="Biometrische Entsperrung abgebrochen.", pt="O desbloqueio biométrico foi cancelado.", nl="Biometrisch ontgrendelen is geannuleerd.", ar="أُلغي الفتح بالمقاييس الحيوية.")
    add("Biometric unlock failed. Try again or use your code.", "SecurityError.biometricsFailed", es="El desbloqueo biométrico ha fallado. Inténtalo de nuevo o usa tu código.", fr="Le déverrouillage biométrique a échoué. Réessayez ou utilisez votre code.", de="Biometrische Entsperrung fehlgeschlagen. Versuche es erneut oder nutze deinen Code.", pt="O desbloqueio biométrico falhou. Tente de novo ou use o código.", nl="Biometrisch ontgrendelen is mislukt. Probeer opnieuw of gebruik je code.", ar="فشل الفتح بالمقاييس الحيوية. أعد المحاولة أو استخدم الرمز.")
    add("Session is locked.", "SecurityError.sessionLocked", es="La sesión está bloqueada.", fr="La session est verrouillée.", de="Die Sitzung ist gesperrt.", pt="A sessão está bloqueada.", nl="De sessie is vergrendeld.", ar="الجلسة مقفلة.")
    add("File not found.", "SecurityError.fileNotFound", es="No se ha encontrado el archivo.", fr="Fichier introuvable.", de="Datei nicht gefunden.", pt="Arquivo não encontrado.", nl="Bestand niet gevonden.", ar="الملف غير موجود.")
    add("Invalid encrypted data.", "SecurityError.invalidBlob", es="Datos cifrados no válidos.", fr="Données chiffrées non valides.", de="Ungültige verschlüsselte Daten.", pt="Dados criptografados inválidos.", nl="Ongeldige versleutelde gegevens.", ar="بيانات مشفّرة غير صالحة.")
    add("Could not create biometric protection: %@", "SecurityError.accessControlCreationFailed", es="No se ha podido crear la protección biométrica: %@", fr="Impossible de créer la protection biométrique : %@", de="Biometrischer Schutz konnte nicht erstellt werden: %@", pt="Não foi possível criar a proteção biométrica: %@", nl="Biometrische beveiliging kon niet worden aangemaakt: %@", ar="تعذّر إنشاء الحماية بالمقاييس الحيوية: %@")
    add(
        "Photos access is off. Open Settings to allow Photos access so you can save items back to your library.",
        "SecurityError.photoLibraryAccessDenied. New wording.",
        es="El acceso a Fotos está desactivado. Abre Ajustes para permitir el acceso a Fotos y poder guardar elementos de nuevo en la biblioteca.",
        fr="L’accès à Photos est désactivé. Ouvrez Réglages pour autoriser l’accès à Photos afin de renvoyer des éléments dans votre photothèque.",
        de="Der Zugriff auf Fotos ist aus. Öffne Einstellungen, um den Fotos-Zugriff zu erlauben, damit du Elemente zurück in die Mediathek sichern kannst.",
        pt="O acesso a Fotos está desativado. Abra Ajustes para permitir o acesso a Fotos e salvar itens de volta na biblioteca.",
        nl="Toegang tot Foto’s staat uit. Open Instellingen om toegang tot Foto’s toe te staan, zodat je items terug naar je bibliotheek kunt bewaren.",
        ar="الوصول إلى الصور متوقف. افتح الإعدادات للسماح بالوصول إلى الصور حتى تتمكن من حفظ العناصر إلى مكتبتك.",
    )
    add("Camera isn’t available on this device.", "SecurityError.cameraUnavailable", es="La cámara no está disponible en este dispositivo.", fr="L’appareil photo n’est pas disponible sur cet appareil.", de="Die Kamera ist auf diesem Gerät nicht verfügbar.", pt="A câmera não está disponível neste dispositivo.", nl="De camera is op dit apparaat niet beschikbaar.", ar="الكاميرا غير متاحة على هذا الجهاز.")
    add(
        "Camera access is off. Open Settings to allow Camera access so you can take photos and videos.",
        "SecurityError.cameraAccessDenied. New wording.",
        es="El acceso a la cámara está desactivado. Abre Ajustes para permitir el acceso a la cámara y poder hacer fotos y vídeos.",
        fr="L’accès à l’appareil photo est désactivé. Ouvrez Réglages pour l’autoriser afin de prendre des photos et des vidéos.",
        de="Der Kamerazugriff ist aus. Öffne Einstellungen, um den Kamerazugriff zu erlauben, damit du Fotos und Videos aufnehmen kannst.",
        pt="O acesso à câmera está desativado. Abra Ajustes para permitir o acesso à câmera e tirar fotos e vídeos.",
        nl="Cameratoegang staat uit. Open Instellingen om cameratoegang toe te staan, zodat je foto’s en video’s kunt maken.",
        ar="الوصول إلى الكاميرا متوقف. افتح الإعدادات للسماح بالوصول إلى الكاميرا حتى تتمكن من التقاط صور وفيديوهات.",
    )
    add("This item is not a regular file or is not supported.", "SecurityError.unsupportedFile", es="Este elemento no es un archivo normal o no es compatible.", fr="Cet élément n’est pas un fichier standard ou n’est pas pris en charge.", de="Dieses Element ist keine reguläre Datei oder wird nicht unterstützt.", pt="Este item não é um arquivo comum ou não é compatível.", nl="Dit item is geen gewoon bestand of wordt niet ondersteund.", ar="هذا العنصر ليس ملفًا عاديًا أو غير مدعوم.")
    add("A preview is not available for this file.", "SecurityError.previewUnavailable", es="No hay vista previa para este archivo.", fr="Aucun aperçu n’est disponible pour ce fichier.", de="Für diese Datei ist keine Vorschau verfügbar.", pt="Não há pré-visualização para este arquivo.", nl="Er is geen voorbeeld voor dit bestand.", ar="لا تتوفر معاينة لهذا الملف.")
    add("This text file is too large to preview safely. You can still share or export it.", "SecurityError.textPreviewTooLarge", es="Este archivo de texto es demasiado grande para previsualizarlo con seguridad. Aún puedes compartirlo o exportarlo.", fr="Ce fichier texte est trop volumineux pour un aperçu sûr. Vous pouvez toujours le partager ou l’exporter.", de="Diese Textdatei ist für eine sichere Vorschau zu groß. Du kannst sie trotzdem teilen oder exportieren.", pt="Este arquivo de texto é grande demais para pré-visualizar com segurança. Você ainda pode compartilhá-lo ou exportá-lo.", nl="Dit tekstbestand is te groot voor een veilig voorbeeld. Je kunt het nog wel delen of exporteren.", ar="ملف النص هذا أكبر من أن يُعاين بأمان. ما زال بإمكانك مشاركته أو تصديره.")
    add("Full photo library access is required to delete originals. Enable it in Settings.", "Photo library deleter.", es="Se necesita acceso completo a la biblioteca de fotos para eliminar los originales. Actívalo en Ajustes.", fr="L’accès complet à la photothèque est requis pour supprimer les originaux. Activez-le dans Réglages.", de="Vollzugriff auf die Mediathek ist nötig, um Originale zu löschen. Aktiviere ihn in den Einstellungen.", pt="É necessário acesso completo à biblioteca de fotos para apagar os originais. Ative isso em Ajustes.", nl="Volledige toegang tot de fotobibliotheek is nodig om originelen te verwijderen. Zet dit aan in Instellingen.", ar="يلزم الوصول الكامل إلى مكتبة الصور لحذف الأصول. فعّله في الإعدادات.")
    add("Could not find the original items in the photo library.", "Photo library deleter.", es="No se han encontrado los elementos originales en la biblioteca de fotos.", fr="Impossible de trouver les éléments d’origine dans la photothèque.", de="Die Originale wurden in der Mediathek nicht gefunden.", pt="Não foi possível encontrar os itens originais na biblioteca de fotos.", nl="De originele items zijn niet in de fotobibliotheek gevonden.", ar="تعذّر العثور على العناصر الأصلية في مكتبة الصور.")
    add("Deletion cancelled.", "Photo library deleter.", es="Eliminación cancelada.", fr="Suppression annulée.", de="Löschen abgebrochen.", pt="Exclusão cancelada.", nl="Verwijderen geannuleerd.", ar="أُلغي الحذف.")
    add("Could not delete originals: %@", "Photo library deleter.", es="No se han podido eliminar los originales: %@", fr="Impossible de supprimer les originaux : %@", de="Originale konnten nicht gelöscht werden: %@", pt="Não foi possível apagar os originais: %@", nl="Originelen konden niet worden verwijderd: %@", ar="تعذّر حذف الأصول: %@")


def viewmodel() -> None:
    add("Rename Folder", "Rename sheet title.", es="Renombrar carpeta", fr="Renommer le dossier", de="Ordner umbenennen", pt="Renomear pasta", nl="Hernoem map", ar="إعادة تسمية المجلد")
    add("New Folder", "Create-folder title.", es="Nueva carpeta", fr="Nouveau dossier", de="Neuer Ordner", pt="Nova pasta", nl="Nieuwe map", ar="مجلد جديد")
    add("New Subfolder", "Create-subfolder title.", es="Nueva subcarpeta", fr="Nouveau sous-dossier", de="Neuer Unterordner", pt="Nova subpasta", nl="Nieuwe submap", ar="مجلد فرعي جديد")
    add("Share outside Memory?", "Disguise: Memory is the hidden vault.", es="¿Compartir fuera de Memoria?", fr="Partager hors de Mémoire ?", de="Außerhalb von Speicher teilen?", pt="Compartilhar fora da Memória?", nl="Delen buiten Geheugen?", ar="مشاركة خارج الذاكرة؟")
    add("Save to Photos?", "Export confirm title.", es="¿Guardar en Fotos?", fr="Enregistrer dans Photos ?", de="In Fotos sichern?", pt="Salvar em Fotos?", nl="Bewaren in Foto’s?", ar="حفظ في الصور؟")
    add("Restore to Photos?", "Export confirm title.", es="¿Restaurar en Fotos?", fr="Restaurer dans Photos ?", de="In Fotos wiederherstellen?", pt="Restaurar em Fotos?", nl="Terugzetten naar Foto’s?", ar="استعادة إلى الصور؟")
    add("Video saved to Memory.", "Disguise: Memory is the hidden vault.", es="Vídeo guardado en Memoria.", fr="Vidéo enregistrée dans Mémoire.", de="Video in Speicher gesichert.", pt="Vídeo salvo na Memória.", nl="Video bewaard in Geheugen.", ar="حُفظ الفيديو في الذاكرة.")
    add("Photo saved to Memory.", "Disguise: Memory is the hidden vault.", es="Foto guardada en Memoria.", fr="Photo enregistrée dans Mémoire.", de="Foto in Speicher gesichert.", pt="Foto salva na Memória.", nl="Foto bewaard in Geheugen.", ar="حُفظت الصورة في الذاكرة.")
    add(
        "Imported. To also remove the originals, allow full photo library access for this app in Settings.",
        "Import notice when limited Photos access.",
        es="Importado. Para eliminar también los originales, permite el acceso completo a la biblioteca de fotos para esta app en Ajustes.",
        fr="Importé. Pour supprimer aussi les originaux, autorisez l’accès complet à la photothèque pour cette app dans Réglages.",
        de="Importiert. Um auch die Originale zu entfernen, erlaube dieser App in den Einstellungen den vollen Mediathek-Zugriff.",
        pt="Importado. Para remover também os originais, permita o acesso completo à biblioteca de fotos para este app em Ajustes.",
        nl="Geïmporteerd. Sta in Instellingen volledige toegang tot de fotobibliotheek toe als je ook de originelen wilt verwijderen.",
        ar="تم الاستيراد. لإزالة الأصول أيضًا، اسمح بالوصول الكامل إلى مكتبة الصور لهذا التطبيق من الإعدادات.",
    )
    add("Couldn't import the selected items. Try again.", "Import failure.", es="No se han podido importar los elementos seleccionados. Inténtalo de nuevo.", fr="Impossible d’importer les éléments sélectionnés. Réessayez.", de="Die ausgewählten Elemente konnten nicht importiert werden. Versuche es erneut.", pt="Não foi possível importar os itens selecionados. Tente de novo.", nl="De geselecteerde items konden niet worden geïmporteerd. Probeer opnieuw.", ar="تعذّر استيراد العناصر المحددة. أعد المحاولة.")
    add("Couldn't import the selected files. Try again.", "File import failure.", es="No se han podido importar los archivos seleccionados. Inténtalo de nuevo.", fr="Impossible d’importer les fichiers sélectionnés. Réessayez.", de="Die ausgewählten Dateien konnten nicht importiert werden. Versuche es erneut.", pt="Não foi possível importar os arquivos selecionados. Tente de novo.", nl="De geselecteerde bestanden konden niet worden geïmporteerd. Probeer opnieuw.", ar="تعذّر استيراد الملفات المحددة. أعد المحاولة.")
    add(
        "Calc could not delete those files. They may be read-only or stored somewhere it isn’t allowed to modify, so delete them in the Files app instead.",
        "Calc is the home-screen name and stays untranslated.",
        es="Calc no ha podido eliminar esos archivos. Puede que sean de solo lectura o estén en un lugar que no puede modificar; elimínalos en la app Archivos.",
        fr="Calc n’a pas pu supprimer ces fichiers. Ils sont peut-être en lecture seule ou stockés là où la modification n’est pas autorisée ; supprimez-les dans l’app Fichiers.",
        de="Calc konnte diese Dateien nicht löschen. Sie sind möglicherweise schreibgeschützt oder an einem Ort, den Calc nicht ändern darf. Lösche sie in der Dateien-App.",
        pt="O Calc não conseguiu apagar esses arquivos. Eles podem ser somente leitura ou estar em um local que ele não pode alterar; apague-os no app Arquivos.",
        nl="Calc kon die bestanden niet verwijderen. Ze zijn mogelijk alleen-lezen of staan ergens waar wijzigingen niet zijn toegestaan. Verwijder ze in de Bestanden-app.",
        ar="تعذّر على Calc حذف تلك الملفات. قد تكون للقراءة فقط أو في مكان لا يُسمح له بتعديله، لذا احذفها من تطبيق الملفات.",
    )
    add("Photo updated.", "Edit saved.", es="Foto actualizada.", fr="Photo mise à jour.", de="Foto aktualisiert.", pt="Foto atualizada.", nl="Foto bijgewerkt.", ar="تم تحديث الصورة.")
    add("Deletion cancelled. Originals were kept.", "User kept originals.", es="Eliminación cancelada. Se han conservado los originales.", fr="Suppression annulée. Les originaux ont été conservés.", de="Löschen abgebrochen. Die Originale wurden behalten.", pt="Exclusão cancelada. Os originais foram mantidos.", nl="Verwijderen geannuleerd. De originelen zijn bewaard.", ar="أُلغي الحذف. أُبقي على الأصول.")
    add("Removed from Favourites.", "Favourite toggle off.", es="Quitado de Favoritos.", fr="Retiré des favoris.", de="Aus Favoriten entfernt.", pt="Removido dos Favoritos.", nl="Verwijderd uit Favorieten.", ar="أُزيل من المفضلة.")
    add("Added to Favourites.", "Favourite toggle on.", es="Añadido a Favoritos.", fr="Ajouté aux favoris.", de="Zu Favoriten hinzugefügt.", pt="Adicionado aos Favoritos.", nl="Toegevoegd aan Favorieten.", ar="أُضيف إلى المفضلة.")
    add("Hidden from All and Favourites.", "Hide-from-library on.", es="Oculto en Todo y Favoritos.", fr="Masqué dans Tout et Favoris.", de="In Alle und Favoriten ausgeblendet.", pt="Oculto em Tudo e Favoritos.", nl="Verborgen in Alles en Favorieten.", ar="مخفي من الكل والمفضلة.")
    add("Shown in All and Favourites.", "Hide-from-library off.", es="Visible en Todo y Favoritos.", fr="Affiché dans Tout et Favoris.", de="In Alle und Favoriten sichtbar.", pt="Visível em Tudo e Favoritos.", nl="Zichtbaar in Alles en Favorieten.", ar="ظاهر في الكل والمفضلة.")
    add("Moved to %@.", "Single-item move. %@ is a folder name.", es="Movido a %@.", fr="Déplacé vers %@.", de="Nach %@ bewegt.", pt="Movido para %@.", nl="Verplaatst naar %@.", ar="نُقل إلى %@.")
    add("Removed from folder.", "Item unfiled.", es="Quitado de la carpeta.", fr="Retiré du dossier.", de="Aus dem Ordner entfernt.", pt="Removido da pasta.", nl="Uit map verwijderd.", ar="أُزيل من المجلد.")
    add("Renamed.", "Item renamed.", es="Nombre cambiado.", fr="Renommé.", de="Umbenannt.", pt="Renomeado.", nl="Hernoemd.", ar="تمت إعادة التسمية.")
    add("Folder renamed.", "Folder renamed.", es="Carpeta renombrada.", fr="Dossier renommé.", de="Ordner umbenannt.", pt="Pasta renomeada.", nl="Map hernoemd.", ar="تمت إعادة تسمية المجلد.")
    add("Folder created.", "Folder created.", es="Carpeta creada.", fr="Dossier créé.", de="Ordner erstellt.", pt="Pasta criada.", nl="Map aangemaakt.", ar="تم إنشاء المجلد.")
    add("Folder deleted.", "Empty folder deleted.", es="Carpeta eliminada.", fr="Dossier supprimé.", de="Ordner gelöscht.", pt="Pasta apagada.", nl="Map verwijderd.", ar="حُذف المجلد.")
    add("Operation cancelled.", "Bulk export cancelled.", es="Operación cancelada.", fr="Opération annulée.", de="Vorgang abgebrochen.", pt="Operação cancelada.", nl="Bewerking geannuleerd.", ar="أُلغي الإجراء.")
    add("Copied to clipboard.", "Copy without TTL.", es="Copiado al portapapeles.", fr="Copié dans le presse-papiers.", de="In die Zwischenablage kopiert.", pt="Copiado para a área de transferência.", nl="Gekopieerd naar het klembord.", ar="نُسخ إلى الحافظة.")
    add("Copied. Clipboard clears in %@.", "Copy with TTL. %@ is 30s or 1m.", es="Copiado. El portapapeles se borra en %@.", fr="Copié. Le presse-papiers s’efface dans %@.", de="Kopiert. Die Zwischenablage wird in %@ gelöscht.", pt="Copiado. A área de transferência é limpa em %@.", nl="Gekopieerd. Het klembord wordt over %@ gewist.", ar="تم النسخ. تُمسح الحافظة خلال %@.")


def intro() -> None:
    add("Skip", "Skips the Vault tour.", es="Omitir", fr="Ignorer", de="Überspringen", pt="Pular", nl="Sla over", ar="تخطي")
    add("Get started", "Finishes the Vault tour.", es="Empezar", fr="Commencer", de="Loslegen", pt="Começar", nl="Aan de slag", ar="ابدأ")
    add("Your Vault", "First tour page title.", es="Tu bóveda", fr="Votre coffre", de="Dein Tresor", pt="Seu cofre", nl="Je kluis", ar="خزنتك")
    add(
        "Items you import stay in encrypted Memory on this device.",
        "Disguise: Memory is the hidden vault.",
        es="Los elementos que importes permanecen en Memoria cifrada en este dispositivo.",
        fr="Les éléments que vous importez restent dans Mémoire chiffrée sur cet appareil.",
        de="Importierte Elemente bleiben in verschlüsseltem Speicher auf diesem Gerät.",
        pt="Os itens que você importar ficam na Memória criptografada neste dispositivo.",
        nl="Items die je importeert blijven in versleuteld Geheugen op dit apparaat.",
        ar="تبقى العناصر التي تستوردها في الذاكرة المشفّرة على هذا الجهاز.",
    )
    add("Add items", "Second tour page and import tip title.", es="Añadir elementos", fr="Ajouter des éléments", de="Elemente hinzufügen", pt="Adicionar itens", nl="Items toevoegen", ar="إضافة عناصر")
    add(
        "Photos, videos, audio, and files from the plus menu.\n\nThey appear in the matching tab.",
        "Tour page for importing.",
        es="Fotos, vídeos, audio y archivos desde el menú más.\n\nAparecen en la pestaña correspondiente.",
        fr="Photos, vidéos, audio et fichiers depuis le menu plus.\n\nIls apparaissent dans l’onglet correspondant.",
        de="Fotos, Videos, Audio und Dateien über das Plus-Menü.\n\nSie erscheinen im passenden Tab.",
        pt="Fotos, vídeos, áudio e arquivos pelo menu de mais.\n\nEles aparecem na aba correspondente.",
        nl="Foto’s, video’s, audio en bestanden via het plusmenu.\n\nZe verschijnen in de bijbehorende tab.",
        ar="صور وفيديو وصوت وملفات من قائمة الزائد.\n\nتظهر في علامة التبويب المناسبة.",
    )
    add("Find items", "Tour page for tabs and folders.", es="Encontrar elementos", fr="Trouver des éléments", de="Elemente finden", pt="Encontrar itens", nl="Items vinden", ar="العثور على العناصر")
    add(
        "Switch Photos, Videos, Audio, and Files in the tabs.\n\nFavourites and folders sit above the grid.\n\nHide from All keeps an item in its folder and out of All.",
        "Tour page for browsing, including Hide from All.",
        es="Cambia entre Fotos, Vídeos, Audio y Archivos en las pestañas.\n\nFavoritos y carpetas están encima de la cuadrícula.\n\nOcultar de Todos deja el elemento en su carpeta y fuera de Todos.",
        fr="Passez de Photos, Vidéos, Audio et Fichiers dans les onglets.\n\nLes favoris et dossiers sont au-dessus de la grille.\n\nMasquer de Tous garde l’élément dans son dossier, hors de Tous.",
        de="Wechsle in den Tabs zwischen Fotos, Videos, Audio und Dateien.\n\nFavoriten und Ordner sitzen über dem Raster.\n\nAus „Alle“ ausblenden behält das Element im Ordner, nicht in Alle.",
        pt="Alterne Fotos, Vídeos, Áudio e Arquivos nas abas.\n\nFavoritos e pastas ficam acima da grade.\n\nOcultar de Todos mantém o item na pasta e fora de Todos.",
        nl="Wissel Foto’s, Video’s, Audio en Bestanden in de tabs.\n\nFavorieten en mappen staan boven het raster.\n\nVerbergen in Alles houdt een item in de map, buiten Alles.",
        ar="بدّل الصور والفيديو والصوت والملفات في علامات التبويب.\n\nالمفضلة والمجلدات فوق الشبكة.\n\nإخفاء من الكل يُبقي العنصر في مجلده خارج الكل.",
    )
    add("Play and view", "Tour page for playback.", es="Reproducir y ver", fr="Lire et afficher", de="Wiedergeben und ansehen", pt="Reproduzir e ver", nl="Afspelen en bekijken", ar="التشغيل والعرض")
    add(
        "Tap an item to open it.\n\nSlideshow plays photos, videos, or audio from the current tab.",
        "Tour page for viewing media.",
        es="Toca un elemento para abrirlo.\n\nEl pase de diapositivas reproduce fotos, vídeos o audio de la pestaña actual.",
        fr="Touchez un élément pour l’ouvrir.\n\nLe diaporama lit photos, vidéos ou audio de l’onglet actuel.",
        de="Tippe auf ein Element, um es zu öffnen.\n\nDie Diashow spielt Fotos, Videos oder Audio aus dem aktuellen Tab.",
        pt="Toque em um item para abri-lo.\n\nA apresentação reproduz fotos, vídeos ou áudio da aba atual.",
        nl="Tik op een item om het te openen.\n\nDe diavoorstelling speelt foto’s, video’s of audio van de huidige tab.",
        ar="اضغط عنصرًا لفتحه.\n\nعرض الشرائح يشغّل الصور أو الفيديو أو الصوت من علامة التبويب الحالية.",
    )
    add("Edit photos and details", "Tour page for photo edits and Info.", es="Edita fotos y detalles", fr="Modifier photos et détails", de="Fotos und Details bearbeiten", pt="Edite fotos e detalhes", nl="Foto’s en details bewerken", ar="تعديل الصور والتفاصيل")
    add(
        "Crop, rotate, or draw on a photo in Memory.\n\nInfo lets you change or remove details such as location before you share.",
        "Tour page for editing photos and Info.",
        es="Recorta, rota o dibuja en una foto en Memoria.\n\nInfo te permite cambiar o quitar detalles como la ubicación antes de compartir.",
        fr="Recadrez, faites pivoter ou dessinez sur une photo dans Mémoire.\n\nInfo vous permet de modifier ou retirer des détails tels que le lieu avant de partager.",
        de="Zuschneiden, drehen oder zeichnen auf einem Foto in Speicher.\n\nInfo lässt dich Details wie den Ort ändern oder entfernen, bevor du teilst.",
        pt="Corte, gire ou desenhe em uma foto na Memória.\n\nInfo permite alterar ou remover detalhes como localização antes de compartilhar.",
        nl="Bijsnijden, draaien of tekenen op een foto in Geheugen.\n\nInfo laat je details zoals locatie wijzigen of verwijderen voordat je deelt.",
        ar="قص أو دوّر أو ارسم على صورة في الذاكرة.\n\nتتيح المعلومات تغيير التفاصيل مثل الموقع أو إزالتها قبل المشاركة.",
    )
    add("Lock when you are done", "Tour page for locking.", es="Bloquea cuando termines", fr="Verrouillez lorsque vous avez terminé", de="Sperre, wenn du fertig bist", pt="Bloqueie quando terminar", nl="Vergrendel als je klaar bent", ar="اقفل عندما تنتهي")
    add(
        "The lock button returns you to the calculator.\n\nHold AC and enter your code to come back.\n\nHold the display if Face ID is on.\n\nAuto-lock can lock for you.",
        "Tour page for locking and returning. Line breaks before each Hold and Auto-lock.",
        es="El botón de bloqueo te devuelve a la calculadora.\n\nMantén AC e introduce tu código para volver.\n\nMantén la pantalla si Face ID está activado.\n\nEl bloqueo automático puede bloquear por ti.",
        fr="Le bouton de verrouillage vous ramène à la calculatrice.\n\nMaintenez AC et saisissez votre code pour revenir.\n\nMaintenez l’affichage si Face ID est activé.\n\nLe verrouillage auto peut verrouiller pour vous.",
        de="Die Sperrtaste bringt dich zurück zum Taschenrechner.\n\nHalte AC und gib deinen Code ein, um zurückzukommen.\n\nHalte die Anzeige, wenn Face ID an ist.\n\nDie automatische Sperre kann für dich sperren.",
        pt="O botão de bloqueio devolve você à calculadora.\n\nSegure AC e digite seu código para voltar.\n\nSegure a tela se o Face ID estiver ativado.\n\nO bloqueio automático pode bloquear por você.",
        nl="De vergrendelknop brengt je terug naar de rekenmachine.\n\nHoud AC ingedrukt en voer je code in om terug te komen.\n\nHoud het display vast als Face ID aan staat.\n\nAutomatisch vergrendelen kan voor je vergrendelen.",
        ar="يعيدك زر القفل إلى الآلة الحاسبة.\n\nاضغط مطولًا على AC وأدخل رمزك للعودة.\n\nاضغط مطولًا على الشاشة إذا كان Face ID قيد التشغيل.\n\nيمكن للقفل التلقائي أن يقفل نيابة عنك.",
    )
    add("Extra security", "Tour page and Settings tip title.", es="Seguridad extra", fr="Sécurité supplémentaire", de="Zusätzlicher Schutz", pt="Segurança extra", nl="Extra beveiliging", ar="أمان إضافي")
    add(
        "Settings has auto-lock, screen capture protection, and a decoy vault with a separate code.\n\nPanic Mode can use shake, flick, face-down, or flip, then open the calculator, Safari, Maps, Music, or Weather.\n\nTest Panic Mode locks Memory without opening another app.",
        "Tour page for Settings security and Panic Mode. Line breaks before Panic and Test.",
        es="Ajustes incluye bloqueo automático, protección frente a capturas y una bóveda señuelo con un código distinto.\n\nEl modo pánico puede usar agitar, un gesto seco, boca abajo o un giro, y abrir la calculadora, Safari, Mapas, Música o Tiempo.\n\nProbar modo pánico bloquea Memoria sin abrir otra app.",
        fr="Réglages propose le verrouillage auto, la protection contre la capture et un coffre leurre avec un code distinct.\n\nLe mode panique peut utiliser une secousse, un geste vif, face vers le bas ou un retournement, puis ouvrir la calculatrice, Safari, Plans, Musique ou Météo.\n\nTester le mode panique verrouille Mémoire sans ouvrir une autre app.",
        de="Einstellungen bietet Autom. Sperre, Schutz vor Bildschirmaufnahme und einen Tarn-Tresor mit eigenem Code.\n\nDer Panikmodus kann Schütteln, Schnippen, Face-down oder Umdrehen nutzen und dann Taschenrechner, Safari, Karten, Musik oder Wetter öffnen.\n\nPanikmodus testen sperrt Speicher, ohne eine andere App zu öffnen.",
        pt="Ajustes tem bloqueio automático, proteção contra captura de tela e um cofre isca com código separado.\n\nO modo pânico pode usar agitar, um gesto seco, tela para baixo ou virar, e abrir a calculadora, Safari, Mapas, Música ou Tempo.\n\nTestar modo pânico bloqueia a Memória sem abrir outro app.",
        nl="Instellingen heeft automatisch vergrendelen, bescherming tegen schermopname en een lokkluis met een aparte code.\n\nPaniekmodus kan schudden, flick, face-down of omdraaien gebruiken en daarna de rekenmachine, Safari, Kaarten, Muziek of Weer openen.\n\nPaniekmodus testen vergrendelt Geheugen zonder een andere app te openen.",
        ar="الإعدادات فيها قفل تلقائي وحماية التقاط الشاشة وخزنة تمويهية برمز منفصل.\n\nوضع الذعر يمكن أن يستخدم الاهتزاز أو النقرة أو الوجه للأسفل أو القلب، ثم يفتح الآلة الحاسبة أو Safari أو الخرائط أو الموسيقى أو الطقس.\n\nاختبار وضع الذعر يقفل الذاكرة دون فتح تطبيق آخر.",
    )
    add(
        "Settings has Light, Dark, and System.\n\nApp Color changes buttons and highlights.\n\nApp Icon is the Home Screen icon, including dark and tinted versions.\n\nBackgrounds stay the same.",
        "Tour page for Appearance, App Color, and App Icon.",
        es="Ajustes tiene Claro, Oscuro y Sistema.\n\nColor de la app cambia botones y resaltes.\n\nEl icono de la app es el de la pantalla de inicio, incluidas las versiones oscura y tintada.\n\nLos fondos no cambian.",
        fr="Réglages propose Clair, Sombre et Système.\n\nCouleur de l’app change les boutons et les surbrillances.\n\nL’icône de l’app est celle de l’écran d’accueil, y compris les versions sombre et teintée.\n\nLes fonds restent identiques.",
        de="Einstellungen hat Hell, Dunkel und System.\n\nApp-Farbe ändert Tasten und Hervorhebungen.\n\nDas App-Symbol ist das auf dem Home-Bildschirm, inklusive dunkler und getönter Varianten.\n\nHintergründe bleiben gleich.",
        pt="Ajustes tem Claro, Escuro e Sistema.\n\nCor do app muda botões e destaques.\n\nO ícone do app é o da Tela de Início, incluindo versões escura e com tom.\n\nOs fundos permanecem iguais.",
        nl="Instellingen heeft Licht, Donker en Systeem.\n\nAppkleur verandert knoppen en accenten.\n\nHet app-icoon is het beginschermicoon, inclusief donkere en getinte versies.\n\nAchtergronden blijven hetzelfde.",
        ar="الإعدادات فيها فاتح وداكن ونظام.\n\nلون التطبيق يغيّر الأزرار والإبراز.\n\nأيقونة التطبيق هي أيقونة الشاشة الرئيسية، بما في ذلك النسختين الداكنة والملونة.\n\nالخلفيات تبقى كما هي.",
    )
    add(
        "Turn on backup in Settings.\n\nFiles upload already encrypted.\n\nYour recovery key is the only way to restore a backup.\n\nIt is shown once. **Write it down** and **keep it in a safe place.**\n\nIf a backup is already in iCloud, setup offers restore on this device.",
        "Tour page for iCloud backup. Recovery key is shown once and must be kept safe.",
        es="Activa la copia en Ajustes.\n\nLos archivos se suben ya cifrados.\n\nTu clave de recuperación es la única forma de restaurar una copia.\n\nSe muestra una vez. **Anótala** y **guárdala en un lugar seguro.**\n\nSi ya hay una copia en iCloud, la configuración ofrece restaurar en este dispositivo.",
        fr="Activez la sauvegarde dans Réglages.\n\nLes fichiers sont envoyés déjà chiffrés.\n\nVotre clé de récupération est le seul moyen de restaurer une sauvegarde.\n\nElle n’est affichée qu’une fois. **Notez-la** et **conservez-la en lieu sûr.**\n\nSi une sauvegarde est déjà dans iCloud, la configuration propose de restaurer sur cet appareil.",
        de="Schalte Backup in Einstellungen ein.\n\nDateien werden bereits verschlüsselt hochgeladen.\n\nDein Wiederherstellungsschlüssel ist der einzige Weg, ein Backup wiederherzustellen.\n\nEr wird nur einmal angezeigt. **Schreib ihn auf** und **bewahre ihn an einem sicheren Ort auf.**\n\nLiegt schon ein Backup in iCloud, bietet die Einrichtung die Wiederherstellung auf diesem Gerät an.",
        pt="Ative o backup em Ajustes.\n\nOs arquivos sobem já criptografados.\n\nSua chave de recuperação é o único jeito de restaurar um backup.\n\nEla aparece só uma vez. **Anote** e **guarde em um lugar seguro.**\n\nSe já houver backup no iCloud, a configuração oferece restaurar neste dispositivo.",
        nl="Zet back-up aan in Instellingen.\n\nBestanden worden al versleuteld geüpload.\n\nJe herstelcode is de enige manier om een back-up terug te zetten.\n\nHij wordt één keer getoond. **Schrijf hem op** en **bewaar hem op een veilige plek.**\n\nAls er al een back-up in iCloud staat, biedt de setup herstel op dit apparaat aan.",
        ar="فعّل النسخ الاحتياطي في الإعدادات.\n\nتُرفع الملفات مشفّرة مسبقًا.\n\nمفتاح الاسترداد هو الطريقة الوحيدة لاستعادة نسخة احتياطية.\n\nيُعرض مرة واحدة. **اكتبه** و**احفظه في مكان آمن.**\n\nإذا كانت هناك نسخة في iCloud، يعرض الإعداد الاستعادة على هذا الجهاز.",
    )
    add("Encrypted iCloud backup", "Tour page for backup.", es="Copia de iCloud cifrada", fr="Sauvegarde iCloud chiffrée", de="Verschlüsseltes iCloud-Backup", pt="Backup do iCloud criptografado", nl="Versleutelde iCloud-back-up", ar="نسخة iCloud احتياطية مشفّرة")
    add(
        "You will see it once. **Write it down** and **keep it in a safe place.**",
        "Recovery key setup: shown once.",
        es="La verás una vez. **Anótala** y **guárdala en un lugar seguro.**",
        fr="Vous ne la verrez qu’une fois. **Notez-la** et **conservez-la en lieu sûr.**",
        de="Du siehst ihn nur einmal. **Schreib ihn auf** und **bewahre ihn an einem sicheren Ort auf.**",
        pt="Você a verá só uma vez. **Anote** e **guarde em um lugar seguro.**",
        nl="Je ziet hem één keer. **Schrijf hem op** en **bewaar hem op een veilige plek.**",
        ar="ستراه مرة واحدة. **اكتبه** و**احفظه في مكان آمن.**",
    )
    add(
        "It is the only way to restore a backup. If you lose it, no one can open the backup.",
        "Recovery key setup: only restore factor.",
        es="Es la única forma de restaurar una copia. Si la pierdes, nadie puede abrirla.",
        fr="C’est le seul moyen de restaurer une sauvegarde. Si vous la perdez, personne ne pourra l’ouvrir.",
        de="Er ist der einzige Weg, ein Backup wiederherzustellen. Geht er verloren, kann niemand das Backup öffnen.",
        pt="É o único jeito de restaurar um backup. Se você a perder, ninguém consegue abri-lo.",
        nl="Het is de enige manier om een back-up terug te zetten. Als je hem kwijtraakt, kan niemand de back-up openen.",
        ar="هو الطريقة الوحيدة لاستعادة نسخة احتياطية. إن فقدته، لا يستطيع أحد فتح النسخة.",
    )
    add(
        "This is the only time your recovery key is shown. **Keep it in a safe place.** It is the only way to restore a backup.",
        "Recovery key reveal warning.",
        es="Esta es la única vez que se muestra tu clave de recuperación. **Guárdala en un lugar seguro.** Es la única forma de restaurar una copia.",
        fr="C’est la seule fois que votre clé de récupération s’affiche. **Conservez-la en lieu sûr.** C’est le seul moyen de restaurer une sauvegarde.",
        de="Das ist das einzige Mal, dass dein Wiederherstellungsschlüssel angezeigt wird. **Bewahre ihn an einem sicheren Ort auf.** Er ist der einzige Weg, ein Backup wiederherzustellen.",
        pt="Esta é a única vez que sua chave de recuperação aparece. **Guarde em um lugar seguro.** É o único jeito de restaurar um backup.",
        nl="Dit is de enige keer dat je herstelcode wordt getoond. **Bewaar hem op een veilige plek.** Het is de enige manier om een back-up terug te zetten.",
        ar="هذه هي المرة الوحيدة التي يظهر فيها مفتاح الاسترداد. **احفظه في مكان آمن.** هو الطريقة الوحيدة لاستعادة نسخة احتياطية.",
    )
    add("Move to another device", "Tour page for device transfer.", es="Mover a otro dispositivo", fr="Transférer vers un autre appareil", de="Auf ein anderes Gerät übertragen", pt="Mover para outro dispositivo", nl="Verplaatsen naar een ander apparaat", ar="النقل إلى جهاز آخر")
    add(
        "Transfer copies Memory straight to a nearby device.\n\nNothing is uploaded.\n\nScan, check the 6-digit match, then unlock with the same code.",
        "Tour page for nearby transfer.",
        es="Transferencia copia Memoria directo a un dispositivo cercano.\n\nNada se sube.\n\nEscanea, comprueba la coincidencia de 6 dígitos y desbloquea con el mismo código.",
        fr="Transfert copie Mémoire directement vers un appareil à proximité.\n\nRien n’est envoyé.\n\nScannez, vérifiez la correspondance à 6 chiffres, puis déverrouillez avec le même code.",
        de="Übertragung kopiert Speicher direkt auf ein Gerät in der Nähe.\n\nNichts wird hochgeladen.\n\nScannen, die 6-stellige Übereinstimmung prüfen, dann mit demselben Code entsperren.",
        pt="A transferência copia a Memória direto para um dispositivo próximo.\n\nNada é enviado.\n\nEscaneie, confira a correspondência de 6 dígitos e desbloqueie com o mesmo código.",
        nl="Overdracht kopieert Geheugen rechtstreeks naar een apparaat in de buurt.\n\nEr wordt niets geüpload.\n\nScan, controleer de 6-cijferige match en ontgrendel met dezelfde code.",
        ar="ينسخ النقل الذاكرة مباشرة إلى جهاز قريب.\n\nلا يُرفع شيء.\n\nامسح، تحقق من تطابق الأرقام الستة، ثم افتح بنفس الرمز.",
    )
    add("Vault tour", "Settings row that replays the intro.", es="Recorrido de la bóveda", fr="Visite du coffre", de="Tresor-Tour", pt="Tour do cofre", nl="Kluisrondleiding", ar="جولة الخزنة")
    add("How to open Memory", "Settings row that replays the calculator coach.", es="Cómo abrir Memoria", fr="Comment ouvrir Mémoire", de="So öffnest du Speicher", pt="Como abrir a Memória", nl="Geheugen openen", ar="كيفية فتح الذاكرة")
    add(
        "Replay the Vault tour, or how to hold AC and the display to open Memory.",
        "Settings Help footer.",
        es="Repite el recorrido de Bóveda, o cómo mantener AC y la pantalla para abrir Memoria.",
        fr="Revoir la visite de Coffre, ou comment maintenir AC et l’affichage pour ouvrir Mémoire.",
        de="Die Tresor-Tour erneut ansehen, oder wie du AC und die Anzeige hältst, um Speicher zu öffnen.",
        pt="Repita o tour do Cofre, ou como segurar AC e a tela para abrir a Memória.",
        nl="Bekijk de Kluisrondleiding opnieuw, of hoe je AC en het display ingedrukt houdt om Geheugen te openen.",
        ar="أعد جولة الخزنة، أو كيفية الضغط مطولًا على AC والشاشة لفتح الذاكرة.",
    )
    add(
        "Use the plus menu to take a photo or import from Photos or Files.",
        "Import tip message.",
        es="Usa el menú más para hacer una foto o importar desde Fotos o Archivos.",
        fr="Utilisez le menu plus pour prendre une photo ou importer depuis Photos ou Fichiers.",
        de="Nutze das Plus-Menü, um ein Foto aufzunehmen oder aus Fotos oder Dateien zu importieren.",
        pt="Use o menu de mais para tirar uma foto ou importar de Fotos ou Arquivos.",
        nl="Gebruik het plusmenu om een foto te maken of te importeren uit Foto’s of Bestanden.",
        ar="استخدم قائمة الزائد لالتقاط صورة أو الاستيراد من الصور أو الملفات.",
    )
    add("Play a slideshow", "Slideshow tip title.", es="Reproducir un pase de diapositivas", fr="Lancer un diaporama", de="Diashow starten", pt="Reproduzir uma apresentação", nl="Start een diavoorstelling", ar="تشغيل عرض الشرائح")
    add(
        "Photos, videos, and audio play from this button.",
        "Slideshow tip message.",
        es="Fotos, vídeos y audio se reproducen desde este botón.",
        fr="Les photos, vidéos et l’audio se lancent depuis ce bouton.",
        de="Fotos, Videos und Audio starten über diese Taste.",
        pt="Fotos, vídeos e áudio são reproduzidos neste botão.",
        nl="Foto’s, video’s en audio starten via deze knop.",
        ar="تُشغَّل الصور والفيديو والصوت من هذا الزر.",
    )
    add(
        "Returns you to the calculator. Hold AC to come back.",
        "Lock tip message.",
        es="Te devuelve a la calculadora. Mantén AC para volver.",
        fr="Vous ramène à la calculatrice. Maintenez AC pour revenir.",
        de="Bringt dich zurück zum Taschenrechner. Halte AC, um zurückzukommen.",
        pt="Devolve você à calculadora. Segure AC para voltar.",
        nl="Brengt je terug naar de rekenmachine. Houd AC ingedrukt om terug te komen.",
        ar="يعيدك إلى الآلة الحاسبة. اضغط مطولًا على AC للعودة.",
    )
    add(
        "Hold AC, then choose a code of at least 8 characters.",
        "First-install Memory coach and AC-key tip.",
        es="Mantén AC y elige un código de al menos 8 caracteres.",
        fr="Maintenez AC, puis choisissez un code d’au moins 8 caractères.",
        de="Halte AC und wähle einen Code mit mindestens 8 Zeichen.",
        pt="Segure AC e escolha um código de pelo menos 8 caracteres.",
        nl="Houd AC ingedrukt en kies een code van minstens 8 tekens.",
        ar="اضغط مطولًا على AC ثم اختر رمزًا من 8 أحرف على الأقل.",
    )
    add(
        "Hold AC and enter your code.\n\nAfter Face ID is on, hold the calculator display.\n\nVoiceOver uses the Open Memory action on AC.",
        "Memory coach page for returning.",
        es="Mantén AC e introduce tu código.\n\nCuando Face ID esté activado, mantén la pantalla de la calculadora.\n\nVoiceOver usa la acción Abrir Memoria en AC.",
        fr="Maintenez AC et saisissez votre code.\n\nUne fois Face ID activé, maintenez l’affichage de la calculatrice.\n\nVoiceOver utilise l’action Ouvrir Mémoire sur AC.",
        de="Halte AC und gib deinen Code ein.\n\nIst Face ID an, halte die Taschenrechneranzeige.\n\nVoiceOver nutzt die Aktion Speicher öffnen auf AC.",
        pt="Segure AC e digite seu código.\n\nCom o Face ID ativado, segure a tela da calculadora.\n\nO VoiceOver usa a ação Abrir Memória em AC.",
        nl="Houd AC ingedrukt en voer je code in.\n\nAls Face ID aan staat, houd je het rekenmachinedisplay vast.\n\nVoiceOver gebruikt de actie Open Geheugen op AC.",
        ar="اضغط مطولًا على AC وأدخل رمزك.\n\nبعد تشغيل Face ID، اضغط مطولًا على شاشة الآلة الحاسبة.\n\nيستخدم VoiceOver إجراء فتح الذاكرة على AC.",
    )
    add(
        "Closes the Memory guide and shows the calculator.",
        "Skip and Get started hint on the Memory coach.",
        es="Cierra la guía de Memoria y muestra la calculadora.",
        fr="Ferme le guide Mémoire et affiche la calculatrice.",
        de="Schließt die Speicher-Anleitung und zeigt den Taschenrechner.",
        pt="Fecha o guia da Memória e mostra a calculadora.",
        nl="Sluit de Geheugen-gids en toont de rekenmachine.",
        ar="يغلق دليل الذاكرة ويُظهر الآلة الحاسبة.",
    )
    add("Memory guide pages", "Accessibility label for the Memory coach indicator.", es="Páginas de la guía de Memoria", fr="Pages du guide Mémoire", de="Seiten der Speicher-Anleitung", pt="Páginas do guia da Memória", nl="Pagina’s van de Geheugen-gids", ar="صفحات دليل الذاكرة")
    add(
        "Shows the next guide page.",
        "Continue hint on the Memory coach.",
        es="Muestra la página siguiente de la guía.",
        fr="Affiche la page suivante du guide.",
        de="Zeigt die nächste Anleitungsseite.",
        pt="Mostra a próxima página do guia.",
        nl="Toont de volgende gids-pagina.",
        ar="يعرض صفحة الدليل التالية.",
    )
    add("Open Settings", "Home tip that points at Settings.", es="Abrir Ajustes", fr="Ouvrir Réglages", de="Einstellungen öffnen", pt="Abrir Ajustes", nl="Open Instellingen", ar="فتح الإعدادات")
    add(
        "Auto-lock, a decoy vault, Panic Mode, and screen capture live in Settings.",
        "Settings tip message.",
        es="El bloqueo automático, la bóveda señuelo, el modo pánico y la protección frente a capturas están en Ajustes.",
        fr="Le verrouillage auto, le coffre leurre, le mode panique et la protection contre la capture sont dans Réglages.",
        de="Autom. Sperre, Tarn-Tresor, Panikmodus und Aufnahmeschutz liegen in Einstellungen.",
        pt="Bloqueio automático, cofre isca, modo pânico e proteção contra captura ficam em Ajustes.",
        nl="Automatisch vergrendelen, lokkluis, Paniekmodus en schermopname staan in Instellingen.",
        ar="القفل التلقائي والخزنة التمويهية ووضع الذعر وحماية الالتقاط في الإعدادات.",
    )
    add(
        "Long-press an item and choose Favourite to find it here.",
        "Favourites tip message.",
        es="Mantén pulsado un elemento y elige Favorito para encontrarlo aquí.",
        fr="Appuyez longuement sur un élément et choisissez Favori pour le retrouver ici.",
        de="Halte ein Element gedrückt und wähle Favorit, um es hier zu finden.",
        pt="Toque e segure um item e escolha Favorito para encontrá-lo aqui.",
        nl="Houd een item ingedrukt en kies Favoriet om het hier terug te vinden.",
        ar="اضغط مطولًا على عنصر واختر المفضلة للعثور عليه هنا.",
    )
    add("Calculator and look", "Settings look tip title.", es="Calculadora y aspecto", fr="Calculatrice et apparence", de="Taschenrechner und Erscheinungsbild", pt="Calculadora e aparência", nl="Rekenmachine en weergave", ar="الآلة الحاسبة والمظهر")
    add(
        "Auto-lock, screen capture protection, and Face ID stay in this section. You can also change your code.",
        "Settings security tip message.",
        es="El bloqueo automático, la protección frente a capturas y Face ID están en esta sección. También puedes cambiar tu código.",
        fr="Le verrouillage auto, la protection contre la capture et Face ID restent dans cette section. Vous pouvez aussi changer votre code.",
        de="Autom. Sperre, Aufnahmeschutz und Face ID bleiben in diesem Abschnitt. Du kannst hier auch deinen Code ändern.",
        pt="Bloqueio automático, proteção contra captura e Face ID ficam nesta seção. Você também pode alterar seu código.",
        nl="Automatisch vergrendelen, bescherming tegen schermopname en Face ID staan in dit gedeelte. Je kunt hier ook je code wijzigen.",
        ar="القفل التلقائي وحماية الالتقاط وFace ID في هذا القسم. يمكنك أيضًا تغيير رمزك.",
    )
    add(
        "Scientific Mode adds extra keys on the calculator. Appearance, App Color, and App Icon change the look.",
        "Settings look tip message.",
        es="El modo científico añade teclas extra en la calculadora. Apariencia, Color de la app e Icono de la app cambian el aspecto.",
        fr="Le mode scientifique ajoute des touches sur la calculatrice. Apparence, Couleur de l’app et Icône de l’app changent l’aspect.",
        de="Der Wissenschaftsmodus ergänzt Tasten auf dem Taschenrechner. Erscheinungsbild, App-Farbe und App-Symbol ändern das Aussehen.",
        pt="O modo científico adiciona teclas extras na calculadora. Aparência, Cor do app e Ícone do app mudam o visual.",
        nl="Wetenschappelijke modus voegt extra toetsen toe op de rekenmachine. Weergave, App-kleur en App-icoon veranderen de look.",
        ar="يضيف الوضع العلمي مفاتيح إضافية على الآلة الحاسبة. المظهر ولون التطبيق وأيقونة التطبيق تغيّر الشكل.",
    )
    add(
        "A separate code opens a harmless vault. Set this up only from the real vault.",
        "Settings decoy tip message.",
        es="Un código distinto abre una bóveda inofensiva. Configúralo solo desde la bóveda real.",
        fr="Un code distinct ouvre un coffre inoffensif. Configurez-le uniquement depuis le vrai coffre.",
        de="Ein eigener Code öffnet einen harmlosen Tresor. Richte das nur im echten Tresor ein.",
        pt="Um código separado abre um cofre inofensivo. Configure isso só no cofre real.",
        nl="Een aparte code opent een onschuldige kluis. Stel dit alleen in vanuit de echte kluis.",
        ar="رمز منفصل يفتح خزنة غير ضارة. اضبط هذا من الخزنة الحقيقية فقط.",
    )
    add(
        "Locks Memory, then can open the calculator, Safari, Maps, Music, or Weather. Choose shake, flick, face-down, or flip. Test Panic Mode locks without opening another app.",
        "Settings Panic Mode tip message.",
        es="Bloquea Memoria y puede abrir la calculadora, Safari, Mapas, Música o Tiempo. Elige agitar, un gesto seco, boca abajo o un giro. Probar modo pánico bloquea sin abrir otra app.",
        fr="Verrouille Mémoire, puis peut ouvrir la calculatrice, Safari, Plans, Musique ou Météo. Choisissez secousse, geste vif, face vers le bas ou retournement. Tester le mode panique verrouille sans ouvrir une autre app.",
        de="Sperrt Speicher und kann Taschenrechner, Safari, Karten, Musik oder Wetter öffnen. Wähle Schütteln, Schnippen, Face-down oder Umdrehen. Panikmodus testen sperrt, ohne eine andere App zu öffnen.",
        pt="Bloqueia a Memória e pode abrir a calculadora, Safari, Mapas, Música ou Tempo. Escolha agitar, um gesto seco, tela para baixo ou virar. Testar modo pânico bloqueia sem abrir outro app.",
        nl="Vergrendelt Geheugen en kan daarna de rekenmachine, Safari, Kaarten, Muziek of Weer openen. Kies schudden, flick, face-down of omdraaien. Paniekmodus testen vergrendelt zonder een andere app te openen.",
        ar="يقفل الذاكرة ثم يمكنه فتح الآلة الحاسبة أو Safari أو الخرائط أو الموسيقى أو الطقس. اختر الاهتزاز أو النقرة أو الوجه للأسفل أو القلب. اختبار وضع الذعر يقفل دون فتح تطبيق آخر.",
    )
    add(
        "Set how long photos stay on screen and how fast videos play.",
        "Settings slideshows tip message.",
        es="Elige cuánto dura cada foto y a qué velocidad se reproducen los vídeos.",
        fr="Réglez la durée des photos et la vitesse des vidéos.",
        de="Lege fest, wie lange Fotos bleiben und wie schnell Videos laufen.",
        pt="Defina quanto tempo as fotos ficam na tela e a velocidade dos vídeos.",
        nl="Stel in hoe lang foto’s in beeld blijven en hoe snel video’s afspelen.",
        ar="حدِّد مدة بقاء الصور على الشاشة وسرعة تشغيل الفيديو.",
    )
    add(
        "Copied images leave the pasteboard after this delay, and always when Memory locks.",
        "Settings clipboard tip message.",
        es="Las imágenes copiadas salen del portapapeles tras este retraso, y siempre al bloquear Memoria.",
        fr="Les images copiées quittent le presse-papiers après ce délai, et toujours lorsque Mémoire se verrouille.",
        de="Kopierte Bilder verlassen die Zwischenablage nach dieser Zeit und immer, wenn Speicher sperrt.",
        pt="As imagens copiadas saem da área de transferência após este atraso, e sempre quando a Memória bloqueia.",
        nl="Gekopieerde afbeeldingen verdwijnen na deze vertraging van het klembord, en altijd wanneer Geheugen vergrendelt.",
        ar="تغادر الصور المنسوخة الحافظة بعد هذا التأخير، ودائمًا عند قفل الذاكرة.",
    )
    add("Replay the tour", "Settings help tip title.", es="Repetir el recorrido", fr="Revoir la visite", de="Tour erneut ansehen", pt="Repetir o tour", nl="Rondleiding opnieuw bekijken", ar="إعادة الجولة")
    add(
        "Open the Vault tour again, or how to hold AC and the display to open Memory.",
        "Settings help tip message.",
        es="Abre de nuevo el recorrido de Bóveda, o cómo mantener AC y la pantalla para abrir Memoria.",
        fr="Rouvrez la visite de Coffre, ou comment maintenir AC et l’affichage pour ouvrir Mémoire.",
        de="Öffne die Tresor-Tour erneut, oder wie du AC und die Anzeige hältst, um Speicher zu öffnen.",
        pt="Abra de novo o tour do Cofre, ou como segurar AC e a tela para abrir a Memória.",
        nl="Open de Kluisrondleiding opnieuw, of hoe je AC en het display ingedrukt houdt om Geheugen te openen.",
        ar="افتح جولة الخزنة مرة أخرى، أو كيفية الضغط مطولًا على AC والشاشة لفتح الذاكرة.",
    )
    add("Media tabs", "Tabs tip title.", es="Pestañas de contenido", fr="Onglets médias", de="Medien-Tabs", pt="Abas de mídia", nl="Mediatabs", ar="علامات تبويب الوسائط")
    add(
        "Filter the library by photos, videos, audio, or files.",
        "Tabs tip message.",
        es="Filtra la biblioteca por fotos, vídeos, audio o archivos.",
        fr="Filtrez la bibliothèque par photos, vidéos, audio ou fichiers.",
        de="Filtere die Mediathek nach Fotos, Videos, Audio oder Dateien.",
        pt="Filtre a biblioteca por fotos, vídeos, áudio ou arquivos.",
        nl="Filter de bibliotheek op foto’s, video’s, audio of bestanden.",
        ar="صفِّ المكتبة حسب الصور أو الفيديو أو الصوت أو الملفات.",
    )
    add("Select items", "Select tip title.", es="Seleccionar elementos", fr="Sélectionner des éléments", de="Elemente auswählen", pt="Selecionar itens", nl="Items selecteren", ar="تحديد العناصر")
    add(
        "Select several items to move, share, or delete them together.",
        "Select tip message.",
        es="Selecciona varios elementos para moverlos, compartirlos o eliminarlos juntos.",
        fr="Sélectionnez plusieurs éléments pour les déplacer, les partager ou les supprimer ensemble.",
        de="Wähle mehrere Elemente, um sie gemeinsam zu bewegen, teilen oder zu löschen.",
        pt="Selecione vários itens para mover, compartilhar ou apagar juntos.",
        nl="Selecteer meerdere items om ze samen te verplaatsen, delen of verwijderen.",
        ar="حدِّد عدة عناصر لنقلها أو مشاركتها أو حذفها معًا.",
    )
    add("Tour pages", "Accessibility label for the intro page indicator.", es="Páginas del recorrido", fr="Pages de la visite", de="Tour-Seiten", pt="Páginas do tour", nl="Pagina’s van de rondleiding", ar="صفحات الجولة")
    add(
        "Closes the tour and opens Vault.",
        "Skip and Get started accessibility hint.",
        es="Cierra el recorrido y abre Bóveda.",
        fr="Ferme la visite et ouvre Coffre.",
        de="Schließt die Tour und öffnet Tresor.",
        pt="Fecha o tour e abre o Cofre.",
        nl="Sluit de rondleiding en opent Kluis.",
        ar="يغلق الجولة ويفتح الخزنة.",
    )
    add(
        "Shows the next tour page.",
        "Continue accessibility hint.",
        es="Muestra la página siguiente del recorrido.",
        fr="Affiche la page suivante de la visite.",
        de="Zeigt die nächste Tour-Seite.",
        pt="Mostra a próxima página do tour.",
        nl="Toont de volgende pagina van de rondleiding.",
        ar="يعرض صفحة الجولة التالية.",
    )
    add(
        "Page %lld of %lld",
        "Tour page position. Positional specifiers.",
        en="Page %1$lld of %2$lld",
        es="Página %1$lld de %2$lld",
        fr="Page %1$lld sur %2$lld",
        de="Seite %1$lld von %2$lld",
        pt="Página %1$lld de %2$lld",
        nl="Pagina %1$lld van %2$lld",
        ar="الصفحة %1$lld من %2$lld",
    )


def vault_home() -> None:
    add("Lock vault", "Toolbar lock. Accessible alternative to panic triggers.", es="Bloquear bóveda", fr="Verrouiller le coffre", de="Tresor sperren", pt="Bloquear cofre", nl="Vergrendel kluis", ar="قفل الخزنة")
    add("Add to vault", "Import menu.", es="Añadir a la bóveda", fr="Ajouter au coffre", de="Zum Tresor hinzufügen", pt="Adicionar ao cofre", nl="Voeg toe aan kluis", ar="إضافة إلى الخزنة")
    add("No favourites yet", "Empty Favourites title.", es="Aún no hay favoritos", fr="Aucun favori pour l’instant", de="Noch keine Favoriten", pt="Nenhum favorito ainda", nl="Nog geen favorieten", ar="لا مفضلة بعد")
    add("Delete from Memory?", "Disguise: Memory is the hidden vault.", es="¿Eliminar de Memoria?", fr="Supprimer de Mémoire ?", de="Aus Speicher löschen?", pt="Apagar da Memória?", nl="Verwijderen uit Geheugen?", ar="حذف من الذاكرة؟")
    add(
        "This permanently removes the encrypted item from Calc.",
        "Calc stays untranslated.",
        es="Esto quita de forma permanente el elemento cifrado de Calc.",
        fr="Cela retire définitivement l’élément chiffré de Calc.",
        de="Dadurch wird das verschlüsselte Element unwiderruflich aus Calc entfernt.",
        pt="Isso remove permanentemente o item criptografado do Calc.",
        nl="Dit verwijdert het versleutelde item blijvend uit Calc.",
        ar="يزيل هذا نهائيًا العنصر المشفّر من Calc.",
    )
    add("Remove from Photos?", "Delete-originals title.", es="¿Quitar de Fotos?", fr="Retirer de Photos ?", de="Aus Fotos entfernen?", pt="Remover de Fotos?", nl="Verwijderen uit Foto’s?", ar="إزالة من الصور؟")
    add("Delete Originals", "Confirm deleting library originals.", es="Eliminar originales", fr="Supprimer les originaux", de="Originale löschen", pt="Apagar originais", nl="Verwijder originelen", ar="حذف الأصول")
    add("Keep Originals", "Keeps library originals.", es="Conservar originales", fr="Conserver les originaux", de="Originale behalten", pt="Manter originais", nl="Behoud originelen", ar="الإبقاء على الأصول")
    add("Imported items are stored in encrypted memory.", "Disguise: encrypted memory is the vault.", es="Los elementos importados se guardan en memoria cifrada.", fr="Les éléments importés sont stockés dans une mémoire chiffrée.", de="Importierte Elemente liegen in verschlüsseltem Speicher.", pt="Itens importados ficam na memória criptografada.", nl="Geïmporteerde items staan in versleuteld geheugen.", ar="تُخزَّن العناصر المستوردة في ذاكرة مشفّرة.")
    add("You can remove the originals from the Photos library. iOS will ask you to confirm.", "Delete-originals body.", es="Puedes quitar los originales de la biblioteca de Fotos. iOS te pedirá confirmación.", fr="Vous pouvez retirer les originaux de la photothèque. iOS vous demandera confirmation.", de="Du kannst die Originale aus der Fotomediathek entfernen. iOS fragt zur Bestätigung.", pt="Você pode remover os originais da biblioteca de Fotos. O iOS pedirá confirmação.", nl="Je kunt de originelen uit de Fotobibliotheek verwijderen. iOS vraagt om bevestiging.", ar="يمكنك إزالة الأصول من مكتبة الصور. سيطلب iOS التأكيد.")
    add("Empty Recently Deleted", "Reminder title.", es="Vaciar Eliminados recientemente", fr="Vider Récemment supprimés", de="Zuletzt Gelöschtes leeren", pt="Esvaziar Apagados recentemente", nl="Onlangs verwijderd legen", ar="إفراغ المحذوفة مؤخرًا")
    add("Got It", "Dismisses a reminder.", es="Entendido", fr="Compris", de="Verstanden", pt="Entendi", nl="Begrepen", ar="حسنًا")
    add("Photos moved the originals to Recently Deleted.", "Photos reminder.", es="Fotos ha movido los originales a Eliminados recientemente.", fr="Photos a déplacé les originaux vers Récemment supprimés.", de="Fotos hat die Originale nach Zuletzt Gelöschtes verschoben.", pt="O app Fotos moveu os originais para Apagados recentemente.", nl="Foto’s heeft de originelen naar Onlangs verwijderd verplaatst.", ar="نقل تطبيق الصور الأصول إلى المحذوفة مؤخرًا.")
    add(
        "Open the Photos app, go to Utilities → Recently Deleted, and delete them there too if you want them gone permanently.",
        "Photos reminder body.",
        es="Abre la app Fotos, ve a Utilidades → Eliminados recientemente y elimínalos también allí si quieres que desaparezcan del todo.",
        fr="Ouvrez l’app Photos, allez dans Utilitaires → Récemment supprimés, et supprimez-les aussi là-bas si vous voulez les retirer définitivement.",
        de="Öffne die Fotos-App, gehe zu Dienstprogramme → Zuletzt Gelöschtes und lösche sie dort ebenfalls, wenn sie endgültig weg sollen.",
        pt="Abra o app Fotos, vá em Utilitários → Apagados recentemente e apague-os também lá se quiser que sumam de vez.",
        nl="Open de Foto’s-app, ga naar Hulpprogramma’s → Onlangs verwijderd en verwijder ze daar ook als je ze definitief wilt wissen.",
        ar="افتح تطبيق الصور، انتقل إلى الأدوات ← المحذوفة مؤخرًا، واحذفها هناك أيضًا إن أردت إزالتها نهائيًا.",
    )
    add("Remove from Files?", "File-originals title.", es="¿Quitar de Archivos?", fr="Retirer de Fichiers ?", de="Aus Dateien entfernen?", pt="Remover de Arquivos?", nl="Verwijderen uit Bestanden?", ar="إزالة من الملفات؟")
    add("Imported files are stored in encrypted memory.", "Disguise: encrypted memory is the vault.", es="Los archivos importados se guardan en memoria cifrada.", fr="Les fichiers importés sont stockés dans une mémoire chiffrée.", de="Importierte Dateien liegen in verschlüsseltem Speicher.", pt="Arquivos importados ficam na memória criptografada.", nl="Geïmporteerde bestanden staan in versleuteld geheugen.", ar="تُخزَّن الملفات المستوردة في ذاكرة مشفّرة.")
    add(
        "You can delete the originals from the Files app. Anything Calc isn’t allowed to modify has to be deleted there yourself.",
        "Calc stays untranslated.",
        es="Puedes eliminar los originales en la app Archivos. Lo que Calc no pueda modificar tendrás que eliminarlo tú allí.",
        fr="Vous pouvez supprimer les originaux dans l’app Fichiers. Tout ce que Calc n’est pas autorisé à modifier doit y être supprimé par vos soins.",
        de="Du kannst die Originale in der Dateien-App löschen. Was Calc nicht ändern darf, musst du dort selbst löschen.",
        pt="Você pode apagar os originais no app Arquivos. O que o Calc não puder alterar precisa ser apagado por você lá.",
        nl="Je kunt de originelen in de Bestanden-app verwijderen. Wat Calc niet mag wijzigen, moet je daar zelf verwijderen.",
        ar="يمكنك حذف الأصول من تطبيق الملفات. ما لا يُسمح لـ Calc بتعديله عليك حذفه بنفسك هناك.",
    )
    add("Files keeps deleted originals in Recently Deleted for up to 30 days.", "Files reminder.", es="Archivos guarda los originales eliminados en Eliminados recientemente hasta 30 días.", fr="Fichiers conserve les originaux supprimés dans Récemment supprimés jusqu’à 30 jours.", de="Dateien behält gelöschte Originale bis zu 30 Tage in Zuletzt Gelöschtes.", pt="O app Arquivos mantém os originais apagados em Apagados recentemente por até 30 dias.", nl="Bestanden bewaart verwijderde originelen tot 30 dagen in Onlangs verwijderd.", ar="يُبقي تطبيق الملفات الأصول المحذوفة في المحذوفة مؤخرًا حتى ٣٠ يومًا.")
    add(
        "Open the Files app, go to Browse → Recently Deleted, and delete them there too if you want them gone permanently.",
        "Files reminder body.",
        es="Abre la app Archivos, ve a Explorar → Eliminados recientemente y elimínalos también allí si quieres que desaparezcan del todo.",
        fr="Ouvrez l’app Fichiers, allez dans Parcourir → Récemment supprimés, et supprimez-les aussi là-bas si vous voulez les retirer définitivement.",
        de="Öffne die Dateien-App, gehe zu Durchsuchen → Zuletzt Gelöschtes und lösche sie dort ebenfalls, wenn sie endgültig weg sollen.",
        pt="Abra o app Arquivos, vá em Explorar → Apagados recentemente e apague-os também lá se quiser que sumam de vez.",
        nl="Open de Bestanden-app, ga naar Bladeren → Onlangs verwijderd en verwijder ze daar ook als je ze definitief wilt wissen.",
        ar="افتح تطبيق الملفات، انتقل إلى استعراض ← المحذوفة مؤخرًا، واحذفها هناك أيضًا إن أردت إزالتها نهائيًا.",
    )
    add("This decrypts a temporary copy outside Memory.", "Disguise: Memory is the hidden vault.", es="Esto descifra una copia temporal fuera de Memoria.", fr="Cela déchiffre une copie temporaire hors de Mémoire.", de="Dadurch wird eine temporäre Kopie außerhalb von Speicher entschlüsselt.", pt="Isso descriptografa uma cópia temporária fora da Memória.", nl="Dit ontcijfert een tijdelijke kopie buiten Geheugen.", ar="يفك هذا تشفير نسخة مؤقتة خارج الذاكرة.")
    add("It will no longer be protected by Calc’s encryption.", "Calc stays untranslated.", es="Dejará de estar protegido por el cifrado de Calc.", fr="Il ne sera plus protégé par le chiffrement de Calc.", de="Es ist dann nicht mehr durch die Verschlüsselung von Calc geschützt.", pt="Ele deixará de estar protegido pela criptografia do Calc.", nl="Het wordt dan niet meer beschermd door de versleuteling van Calc.", ar="لن يعود محميًا بتشفير Calc.")
    add("They will no longer be protected by Calc’s encryption.", "Bulk share warning. Calc stays untranslated.", es="Dejarán de estar protegidos por el cifrado de Calc.", fr="Ils ne seront plus protégés par le chiffrement de Calc.", de="Sie sind dann nicht mehr durch die Verschlüsselung von Calc geschützt.", pt="Eles deixarão de estar protegidos pela criptografia do Calc.", nl="Ze worden dan niet meer beschermd door de versleuteling van Calc.", ar="لن تعود محمية بتشفير Calc.")
    add("This puts the file back in the Photos library, where it is no longer protected by Calc’s encryption.", "Calc stays untranslated.", es="Esto devuelve el archivo a la biblioteca de Fotos, donde ya no lo protege el cifrado de Calc.", fr="Cela renvoie le fichier dans la photothèque, où il n’est plus protégé par le chiffrement de Calc.", de="Dadurch landet die Datei wieder in der Fotomediathek und ist nicht mehr durch Calcs Verschlüsselung geschützt.", pt="Isso devolve o arquivo à biblioteca de Fotos, onde deixa de estar protegido pela criptografia do Calc.", nl="Hierdoor gaat het bestand terug naar de Fotobibliotheek, waar het niet meer door de versleuteling van Calc wordt beschermd.", ar="يعيد هذا الملف إلى مكتبة الصور حيث لا يعود محميًا بتشفير Calc.")
    add("The encrypted copy is deleted from Memory.", "Disguise: Memory is the hidden vault.", es="Se elimina la copia cifrada de Memoria.", fr="La copie chiffrée est supprimée de Mémoire.", de="Die verschlüsselte Kopie wird aus Speicher gelöscht.", pt="A cópia criptografada é apagada da Memória.", nl="De versleutelde kopie wordt uit Geheugen verwijderd.", ar="تُحذف النسخة المشفّرة من الذاكرة.")
    add("The encrypted copies stay in Memory.", "Disguise: Memory is the hidden vault.", es="Las copias cifradas permanecen en Memoria.", fr="Les copies chiffrées restent dans Mémoire.", de="Die verschlüsselten Kopien bleiben in Speicher.", pt="As cópias criptografadas permanecem na Memória.", nl="De versleutelde kopieën blijven in Geheugen.", ar="تبقى النسخ المشفّرة في الذاكرة.")
    add("The encrypted copies will be deleted from Memory.", "Disguise: Memory is the hidden vault.", es="Se eliminarán las copias cifradas de Memoria.", fr="Les copies chiffrées seront supprimées de Mémoire.", de="Die verschlüsselten Kopien werden aus Speicher gelöscht.", pt="As cópias criptografadas serão apagadas da Memória.", nl="De versleutelde kopieën worden uit Geheugen verwijderd.", ar="ستُحذف النسخ المشفّرة من الذاكرة.")
    add("The encrypted copies are deleted from Memory.", "Disguise: Memory is the hidden vault.", es="Se eliminan las copias cifradas de Memoria.", fr="Les copies chiffrées sont supprimées de Mémoire.", de="Die verschlüsselten Kopien werden aus Speicher gelöscht.", pt="As cópias criptografadas são apagadas da Memória.", nl="De versleutelde kopieën worden uit Geheugen verwijderd.", ar="تُحذف النسخ المشفّرة من الذاكرة.")
    add("Locks the vault and returns to the calculator.", "Lock button hint.", es="Bloquea la bóveda y vuelve a la calculadora.", fr="Verrouille le coffre et revient à la calculatrice.", de="Sperrt den Tresor und kehrt zum Taschenrechner zurück.", pt="Bloqueia o cofre e volta à calculadora.", nl="Vergrendelt de kluis en keert terug naar de rekenmachine.", ar="يقفل الخزنة ويعود إلى الآلة الحاسبة.")
    add(
        "Locks the vault and returns to the calculator. Use this as the accessible alternative to sensor panic triggers.",
        "Accessible panic alternative.",
        es="Bloquea la bóveda y vuelve a la calculadora. Úsalo como alternativa accesible a los activadores de pánico por sensores.",
        fr="Verrouille le coffre et revient à la calculatrice. Utilisez ceci comme alternative accessible aux déclencheurs de panique par capteurs.",
        de="Sperrt den Tresor und kehrt zum Taschenrechner zurück. Nutze das als barrierefreie Alternative zu den Sensor-Panikauslösern.",
        pt="Bloqueia o cofre e volta à calculadora. Use isto como alternativa acessível aos gatilhos de pânico por sensores.",
        nl="Vergrendelt de kluis en keert terug naar de rekenmachine. Gebruik dit als toegankelijk alternatief voor sensor-paniektriggers.",
        ar="يقفل الخزنة ويعود إلى الآلة الحاسبة. استخدم هذا بديلًا ميسَّرًا لمحفّزات الذعر بالحساسات.",
    )
    add("Start slideshow", "Toolbar slideshow.", es="Iniciar pase de diapositivas", fr="Lancer le diaporama", de="Diaschau starten", pt="Iniciar apresentação", nl="Start diavoorstelling", ar="بدء العرض")
    add("Start Slideshow", "Context menu slideshow.", es="Iniciar pase de diapositivas", fr="Lancer le diaporama", de="Diaschau starten", pt="Iniciar apresentação", nl="Start diavoorstelling", ar="بدء العرض")
    add("No photos or videos are available.", "Empty slideshow hint.", es="No hay fotos ni vídeos disponibles.", fr="Aucune photo ni vidéo n’est disponible.", de="Keine Fotos oder Videos verfügbar.", pt="Não há fotos nem vídeos disponíveis.", nl="Er zijn geen foto’s of video’s beschikbaar.", ar="لا صور ولا فيديوهات متاحة.")
    add("No audio is available.", "Empty audio slideshow hint.", es="No hay audio disponible.", fr="Aucun audio n’est disponible.", de="Kein Audio verfügbar.", pt="Não há áudio disponível.", nl="Er is geen audio beschikbaar.", ar="لا يوجد صوت.")
    add("Playback rate for each track in the slideshow.", "Audio slideshow settings footer.", es="Velocidad de reproducción de cada pista del pase.", fr="Vitesse de lecture de chaque morceau du diaporama.", de="Wiedergabegeschwindigkeit für jedes Stück in der Diaschau.", pt="Velocidade de reprodução de cada faixa da apresentação.", nl="Afspeelsnelheid voor elk nummer in de diavoorstelling.", ar="سرعة تشغيل كل مقطع في العرض.")
    add("Opens the slideshow.", "Slideshow hint.", es="Abre el pase de diapositivas.", fr="Ouvre le diaporama.", de="Öffnet die Diaschau.", pt="Abre a apresentação.", nl="Opent de diavoorstelling.", ar="يفتح العرض.")
    add("Takes a photo or video, imports from Photos or Files, or creates a folder.", "Add-to-vault hint.", es="Hace una foto o un vídeo, importa desde Fotos o Archivos, o crea una carpeta.", fr="Prend une photo ou une vidéo, importe depuis Photos ou Fichiers, ou crée un dossier.", de="Nimmt ein Foto oder Video auf, importiert aus Fotos oder Dateien oder erstellt einen Ordner.", pt="Tira uma foto ou vídeo, importa de Fotos ou Arquivos, ou cria uma pasta.", nl="Maakt een foto of video, importeert uit Foto’s of Bestanden, of maakt een map.", ar="يلتقط صورة أو فيديو، أو يستورد من الصور أو الملفات، أو ينشئ مجلدًا.")
    add("Loading vault", "Loading overlay.", es="Cargando bóveda", fr="Chargement du coffre", de="Tresor wird geladen", pt="Carregando cofre", nl="Kluis laden", ar="جارٍ تحميل الخزنة")
    add("Nothing here yet", "Empty All title.", es="Aún no hay nada", fr="Rien pour l’instant", de="Noch nichts hier", pt="Nada aqui ainda", nl="Nog niets hier", ar="لا شيء هنا بعد")
    add("Imported items appear here automatically.", "Empty All subtitle.", es="Los elementos importados aparecen aquí automáticamente.", fr="Les éléments importés apparaissent ici automatiquement.", de="Importierte Elemente erscheinen hier automatisch.", pt="Itens importados aparecem aqui automaticamente.", nl="Geïmporteerde items verschijnen hier automatisch.", ar="تظهر العناصر المستوردة هنا تلقائيًا.")
    add("Long-press an item and choose Favourite.", "Empty Favourites subtitle.", es="Mantén pulsado un elemento y elige Favorito.", fr="Appuyez longuement sur un élément et choisissez Favori.", de="Halte ein Element gedrückt und wähle Favorit.", pt="Toque e segure um item e escolha Favorito.", nl="Houd een item ingedrukt en kies Favoriet.", ar="اضغط مطولًا على عنصر واختر المفضلة.")
    add("Import while this folder is selected, or use Move to…", "Empty folder subtitle.", es="Importa con esta carpeta seleccionada o usa Mover a…", fr="Importez pendant que ce dossier est sélectionné, ou utilisez Déplacer vers…", de="Importiere bei ausgewähltem Ordner oder nutze Bewegen nach …", pt="Importe com esta pasta selecionada ou use Mover para…", nl="Importeer terwijl deze map is geselecteerd, of gebruik Verplaats naar…", ar="استورد بينما هذا المجلد محدَّد، أو استخدم نقل إلى…")
    add("Empty folder", "Unknown folder empty title.", es="Carpeta vacía", fr="Dossier vide", de="Leerer Ordner", pt="Pasta vazia", nl="Lege map", ar="مجلد فارغ")
    add("Take Photo or Video", "Import menu.", es="Hacer foto o vídeo", fr="Prendre une photo ou une vidéo", de="Foto oder Video aufnehmen", pt="Tirar foto ou vídeo", nl="Maak foto of video", ar="التقاط صورة أو فيديو")
    add("Import from Photos", "Import menu.", es="Importar desde Fotos", fr="Importer depuis Photos", de="Aus Fotos importieren", pt="Importar de Fotos", nl="Importeer uit Foto’s", ar="استيراد من الصور")
    add("Import from Files", "Import menu.", es="Importar desde Archivos", fr="Importer depuis Fichiers", de="Aus Dateien importieren", pt="Importar de Arquivos", nl="Importeer uit Bestanden", ar="استيراد من الملفات")
    add("Unfavourite", "Remove favourite.", es="Quitar de favoritos", fr="Retirer des favoris", de="Favorit entfernen", pt="Desfavoritar", nl="Verwijder favoriet", ar="إزالة من المفضلة")
    add("Favourite", "Mark favourite.", es="Favorito", fr="Favori", de="Favorit", pt="Favorito", nl="Favoriet", ar="مفضلة")
    add("Move to…", "Move sheet.", es="Mover a…", fr="Déplacer vers…", de="Bewegen nach …", pt="Mover para…", nl="Verplaats naar…", ar="نقل إلى…")
    add("Show in All", "Unhide from library.", es="Mostrar en Todo", fr="Afficher dans Tout", de="In Alle einblenden", pt="Mostrar em Tudo", nl="Toon in Alles", ar="إظهار في الكل")
    add("Hide from All", "Hide from library.", es="Ocultar de Todo", fr="Masquer dans Tout", de="Aus Alle ausblenden", pt="Ocultar de Tudo", nl="Verberg in Alles", ar="إخفاء من الكل")
    add("Hidden from All", "Accessibility value.", es="Oculto de Todo", fr="Masqué dans Tout", de="Aus Alle ausgeblendet", pt="Oculto de Tudo", nl="Verborgen in Alles", ar="مخفي من الكل")
    add("Share…", "Share menu.", es="Compartir…", fr="Partager…", de="Teilen …", pt="Compartilhar…", nl="Deel…", ar="مشاركة…")
    add("Save to Photos", "Export action.", es="Guardar en Fotos", fr="Enregistrer dans Photos", de="In Fotos sichern", pt="Salvar em Fotos", nl="Bewaar in Foto’s", ar="حفظ في الصور")
    add("Restore to Photos", "Export action.", es="Restaurar en Fotos", fr="Restaurer dans Photos", de="In Fotos wiederherstellen", pt="Restaurar em Fotos", nl="Zet terug naar Foto’s", ar="استعادة إلى الصور")
    add("More actions", "Overflow menu.", es="Más acciones", fr="Plus d’actions", de="Weitere Aktionen", pt="Mais ações", nl="Meer acties", ar="المزيد من الإجراءات")
    add("Select Items", "Empty selection title.", es="Seleccionar elementos", fr="Sélectionner des éléments", de="Elemente auswählen", pt="Selecionar itens", nl="Selecteer items", ar="تحديد عناصر")
    add("Dismiss notification", "Notice banner close.", es="Descartar notificación", fr="Ignorer la notification", de="Mitteilung schließen", pt="Dispensar notificação", nl="Sluit melding", ar="إغلاق الإشعار")
    add("Double-tap to deselect.", "Selection hint.", es="Toca dos veces para anular la selección.", fr="Touchez deux fois pour désélectionner.", de="Doppeltippen zum Aufheben der Auswahl.", pt="Toque duas vezes para desmarcar.", nl="Dubbeltik om te deselecteren.", ar="اضغط مرتين لإلغاء التحديد.")
    add("Double-tap to select.", "Selection hint.", es="Toca dos veces para seleccionar.", fr="Touchez deux fois pour sélectionner.", de="Doppeltippen zum Auswählen.", pt="Toque duas vezes para selecionar.", nl="Dubbeltik om te selecteren.", ar="اضغط مرتين للتحديد.")
    add("Double-tap to open. Use the actions rotor for item options.", "Grid item hint.", es="Toca dos veces para abrir. Usa el rotor de acciones para las opciones del elemento.", fr="Touchez deux fois pour ouvrir. Utilisez le rotor Actions pour les options de l’élément.", de="Doppeltippen zum Öffnen. Nutze den Aktionen-Rotor für Elementoptionen.", pt="Toque duas vezes para abrir. Use o rotor de ações para as opções do item.", nl="Dubbeltik om te openen. Gebruik de acties-rotor voor itemopties.", ar="اضغط مرتين للفتح. استخدم دوار الإجراءات لخيارات العنصر.")
    add("Add to Favourites", "Accessibility action.", es="Añadir a Favoritos", fr="Ajouter aux favoris", de="Zu Favoriten hinzufügen", pt="Adicionar aos Favoritos", nl="Voeg toe aan Favorieten", ar="إضافة إلى المفضلة")
    add("Remove from Favourites", "Accessibility action.", es="Quitar de Favoritos", fr="Retirer des favoris", de="Aus Favoriten entfernen", pt="Remover dos Favoritos", nl="Verwijder uit Favorieten", ar="إزالة من المفضلة")
    add("Move to Folder", "Accessibility action.", es="Mover a carpeta", fr="Déplacer vers un dossier", de="In Ordner bewegen", pt="Mover para pasta", nl="Verplaats naar map", ar="نقل إلى مجلد")
    add("Photo", "Item type.", es="Foto", fr="Photo", de="Foto", pt="Foto", nl="Foto", ar="صورة")
    add("Video", "Item type.", es="Vídeo", fr="Vidéo", de="Video", pt="Vídeo", nl="Video", ar="فيديو")
    add("File", "Item type.", es="Archivo", fr="Fichier", de="Datei", pt="Arquivo", nl="Bestand", ar="ملف")
    add("audio files", "Empty-state noun for the Audio tab.", es="archivos de audio", fr="fichiers audio", de="Audiodateien", pt="arquivos de áudio", nl="audiobestanden", ar="ملفات صوتية")
    add("No additional status", "Accessibility value when not favourite or hidden.", es="Sin estado adicional", fr="Aucun statut supplémentaire", de="Kein weiterer Status", pt="Nenhum status adicional", nl="Geen extra status", ar="لا حالة إضافية")
    add("Keep in Memory", "Disguise: Memory is the hidden vault.", es="Conservar en Memoria", fr="Conserver dans Mémoire", de="In Speicher behalten", pt="Manter na Memória", nl="Bewaar in Geheugen", ar="الإبقاء في الذاكرة")
    add("Stay encrypted, shown under All", "Keep-in-Memory subtitle.", es="Siguen cifrados y visibles en Todo", fr="Restent chiffrés, affichés dans Tout", de="Bleiben verschlüsselt, unter Alle sichtbar", pt="Continuam criptografados, visíveis em Tudo", nl="Blijven versleuteld, zichtbaar onder Alles", ar="تبقى مشفّرة وتظهر تحت الكل")
    add("Move to Another Folder…", "Folder-delete option.", es="Mover a otra carpeta…", fr="Déplacer vers un autre dossier…", de="In einen anderen Ordner bewegen …", pt="Mover para outra pasta…", nl="Verplaats naar andere map…", ar="نقل إلى مجلد آخر…")
    add("Pick a destination", "Move-folder subtitle.", es="Elige un destino", fr="Choisir une destination", de="Ziel wählen", pt="Escolha um destino", nl="Kies een bestemming", ar="اختر وجهة")
    add("Return to the camera roll, then remove from Memory", "Disguise: Memory is the hidden vault.", es="Volver al carrete y luego quitar de Memoria", fr="Renvoyer dans la pellicule, puis retirer de Mémoire", de="Zurück ins Kameraroll, dann aus Speicher entfernen", pt="Devolver ao rolo da câmera e depois remover da Memória", nl="Terug naar de camerarol, daarna uit Geheugen verwijderen", ar="إعادة إلى ألبوم الكاميرا ثم الإزالة من الذاكرة")
    add("This folder is empty.", "Empty-folder delete.", es="Esta carpeta está vacía.", fr="Ce dossier est vide.", de="Dieser Ordner ist leer.", pt="Esta pasta está vazia.", nl="Deze map is leeg.", ar="هذا المجلد فارغ.")
    add("Its subfolders will be deleted too.", "Folder delete.", es="También se eliminarán sus subcarpetas.", fr="Ses sous-dossiers seront également supprimés.", de="Die Unterordner werden ebenfalls gelöscht.", pt="As subpastas também serão apagadas.", nl="De submappen worden ook verwijderd.", ar="ستُحذف مجلداته الفرعية أيضًا.")
    add("What should happen to them?", "Folder-delete prompt.", es="¿Qué debe ocurrir con ellos?", fr="Que doit-il leur arriver ?", de="Was soll mit ihnen geschehen?", pt="O que deve acontecer com eles?", nl="Wat moet er met ze gebeuren?", ar="ماذا ينبغي أن يحدث لها؟")
    add("No Folder", "Unfiled destination.", es="Sin carpeta", fr="Aucun dossier", de="Kein Ordner", pt="Nenhuma pasta", nl="Geen map", ar="بدون مجلد")
    add("This folder holds %lld items.", "Folder-delete count. Use with plural catalog if extracted.", es="Esta carpeta contiene %lld elementos.", fr="Ce dossier contient %lld éléments.", de="Dieser Ordner enthält %lld Elemente.", pt="Esta pasta contém %lld itens.", nl="Deze map bevat %lld items.", ar="يحوي هذا المجلد %lld عنصرًا.")
    add("Selects multiple items for group actions.", "Select button hint.", es="Selecciona varios elementos para acciones de grupo.", fr="Sélectionne plusieurs éléments pour des actions groupées.", de="Wählt mehrere Elemente für Gruppenaktionen aus.", pt="Seleciona vários itens para ações em grupo.", nl="Selecteert meerdere items voor groepsacties.", ar="يحدد عدة عناصر لإجراءات جماعية.")
    add("Vault temporarily hidden", "Snapshot shield.", es="Bóveda oculta temporalmente", fr="Coffre temporairement masqué", de="Tresor vorübergehend ausgeblendet", pt="Cofre temporariamente oculto", nl="Kluis tijdelijk verborgen", ar="الخزنة مخفية مؤقتًا")
    add("Vault setup", "Root announcement.", es="Configuración de la bóveda", fr="Configuration du coffre", de="Tresor-Einrichtung", pt="Configuração do cofre", nl="Kluis instellen", ar="إعداد الخزنة")
    add("Vault setup complete", "Setup success announcement.", es="Configuración de la bóveda completada", fr="Configuration du coffre terminée", de="Tresor-Einrichtung abgeschlossen", pt="Configuração do cofre concluída", nl="Kluisinstelling voltooid", ar="اكتمل إعداد الخزنة")
    add("Store Memory", "Disguise: setup title. Memory is the hidden vault.", es="Guardar Memoria", fr="Stocker Mémoire", de="Speicher sichern", pt="Armazenar Memória", nl="Geheugen opslaan", ar="تخزين الذاكرة")
    add("Choose a code to protect calculator memory. At least 8 characters.", "Disguise: calculator memory is the vault.", es="Elige un código para proteger la memoria de la calculadora. Al menos 8 caracteres.", fr="Choisissez un code pour protéger la mémoire de la calculatrice. Au moins 8 caractères.", de="Wähle einen Code, um den Taschenrechner-Speicher zu schützen. Mindestens 8 Zeichen.", pt="Escolha um código para proteger a memória da calculadora. Pelo menos 8 caracteres.", nl="Kies een code om het rekenmachinegeheugen te beschermen. Minimaal 8 tekens.", ar="اختر رمزًا لحماية ذاكرة الآلة الحاسبة. ٨ أحرف على الأقل.")
    add("Confirm code", "Setup field.", es="Confirmar código", fr="Confirmer le code", de="Code bestätigen", pt="Confirmar código", nl="Bevestig code", ar="تأكيد الرمز")
    add("Vault code", "Setup accessibility label.", es="Código de la bóveda", fr="Code du coffre", de="Tresor-Code", pt="Código do cofre", nl="Kluiscode", ar="رمز الخزنة")
    add("Confirm vault code", "Setup accessibility label.", es="Confirmar código de la bóveda", fr="Confirmer le code du coffre", de="Tresor-Code bestätigen", pt="Confirmar código do cofre", nl="Bevestig kluiscode", ar="تأكيد رمز الخزنة")
    add("At least 8 characters.", "Code hint.", es="Al menos 8 caracteres.", fr="Au moins 8 caractères.", de="Mindestens 8 Zeichen.", pt="Pelo menos 8 caracteres.", nl="Minimaal 8 tekens.", ar="٨ أحرف على الأقل.")
    add("Back to calculator", "Setup back button.", es="Volver a la calculadora", fr="Retour à la calculatrice", de="Zurück zum Taschenrechner", pt="Voltar à calculadora", nl="Terug naar rekenmachine", ar="العودة إلى الآلة الحاسبة")
    add("Cancels vault setup.", "Setup back hint.", es="Cancela la configuración de la bóveda.", fr="Annule la configuration du coffre.", de="Bricht die Tresor-Einrichtung ab.", pt="Cancela a configuração do cofre.", nl="Annuleert het instellen van de kluis.", ar="يلغي إعداد الخزنة.")
    add("Creates the encrypted vault.", "Continue hint when ready.", es="Crea la bóveda cifrada.", fr="Crée le coffre chiffré.", de="Erstellt den verschlüsselten Tresor.", pt="Cria o cofre criptografado.", nl="Maakt de versleutelde kluis.", ar="ينشئ الخزنة المشفّرة.")
    add("Enter matching codes of at least 8 characters.", "Continue hint when blocked.", es="Introduce códigos coincidentes de al menos 8 caracteres.", fr="Saisissez des codes identiques d’au moins 8 caractères.", de="Gib übereinstimmende Codes mit mindestens 8 Zeichen ein.", pt="Digite códigos iguais com pelo menos 8 caracteres.", nl="Voer overeenkomende codes van minstens 8 tekens in.", ar="أدخل رمزين متطابقين من ٨ أحرف على الأقل.")
    add("Use %@", "Setup biometric toggle. %@ is Face ID or similar.", es="Usar %@", fr="Utiliser %@", de="%@ verwenden", pt="Usar %@", nl="Gebruik %@", ar="استخدام %@")
    add("Password strength", "Setup meter.", es="Solidez de la contraseña", fr="Robustesse du mot de passe", de="Passwortstärke", pt="Força da senha", nl="Wachtwoordsterkte", ar="قوة كلمة السر")
    add("Weak", "Password strength.", es="Débil", fr="Faible", de="Schwach", pt="Fraca", nl="Zwak", ar="ضعيفة")
    add("Okay", "Password strength.", es="Aceptable", fr="Correcte", de="Okay", pt="Razoável", nl="Redelijk", ar="مقبولة")
    add("Strong", "Password strength.", es="Fuerte", fr="Robuste", de="Stark", pt="Forte", nl="Sterk", ar="قوية")
    add("No Details", "Info empty title.", es="Sin detalles", fr="Aucun détail", de="Keine Details", pt="Sem detalhes", nl="Geen details", ar="لا تفاصيل")
    add("Type", "Info row.", es="Tipo", fr="Type", de="Typ", pt="Tipo", nl="Type", ar="النوع")
    add("Size", "Info row.", es="Tamaño", fr="Taille", de="Größe", pt="Tamanho", nl="Grootte", ar="الحجم")
    add("Stored", "Info row.", es="Almacenado", fr="Stocké", de="Gespeichert", pt="Armazenado", nl="Opgeslagen", ar="مخزَّن")
    add("Folder", "Info row.", es="Carpeta", fr="Dossier", de="Ordner", pt="Pasta", nl="Map", ar="المجلد")
    add("Unfiled", "Item not in a folder.", es="Sin archivar", fr="Non classé", de="Nicht abgelegt", pt="Sem pasta", nl="Niet ingedeeld", ar="غير مصنَّف")
    add("Filed", "Item is in a folder.", es="Archivado", fr="Classé", de="Abgelegt", pt="Em pasta", nl="Ingedeeld", ar="مصنَّف")
    add("Delete Folder", "Folder context menu.", es="Eliminar carpeta", fr="Supprimer le dossier", de="Ordner löschen", pt="Apagar pasta", nl="Verwijder map", ar="حذف المجلد")


def calculator() -> None:
    add("Backspace", "Calculator key.", es="Retroceso", fr="Retour arrière", de="Rücktaste", pt="Backspace", nl="Backspace", ar="مسافة للخلف")
    add("Plus or minus", "Sign-toggle key.", es="Más o menos", fr="Plus ou moins", de="Plus oder minus", pt="Mais ou menos", nl="Plus of min", ar="زائد أو ناقص")
    add("Unlock with biometrics", "Hidden display action.", es="Desbloquear con biometría", fr="Déverrouiller par biométrie", de="Mit Biometrie entsperren", pt="Desbloquear com biometria", nl="Ontgrendelen met biometrie", ar="فتح بالمقاييس الحيوية")
    add("Open Memory", "Disguise: Memory is the hidden vault.", es="Abrir Memoria", fr="Ouvrir Mémoire", de="Speicher öffnen", pt="Abrir Memória", nl="Open Geheugen", ar="فتح الذاكرة")
    add("Calculator display", "Readout accessibility label.", es="Pantalla de la calculadora", fr="Affichage de la calculatrice", de="Taschenrechneranzeige", pt="Tela da calculadora", nl="Rekenmachinedisplay", ar="شاشة الآلة الحاسبة")
    add("Recall", "Unlock existing Memory. Disguise.", es="Recuperar", fr="Rappel", de="Abrufen", pt="Recuperar", nl="Ophalen", ar="استرجاع")
    add("Store", "First-time Memory setup. Disguise.", es="Guardar", fr="Stocker", de="Sichern", pt="Armazenar", nl="Opslaan", ar="تخزين")
    add("Enter code", "Memory sheet field. Disguise.", es="Introduce el código", fr="Saisir le code", de="Code eingeben", pt="Digite o código", nl="Voer code in", ar="أدخل الرمز")
    add("Shows the current calculation.", "Display hint.", es="Muestra el cálculo actual.", fr="Affiche le calcul en cours.", de="Zeigt die aktuelle Berechnung.", pt="Mostra o cálculo atual.", nl="Toont de huidige berekening.", ar="يعرض العملية الحالية.")
    add(
        "Double-tap to clear. Use the Open Memory action to access protected memory.",
        "Disguise: protected memory is the vault, spoken as a calculator feature.",
        es="Toca dos veces para borrar. Usa la acción Abrir Memoria para acceder a la memoria protegida.",
        fr="Touchez deux fois pour effacer. Utilisez l’action Ouvrir Mémoire pour accéder à la mémoire protégée.",
        de="Doppeltippen zum Löschen. Nutze die Aktion „Speicher öffnen“, um auf den geschützten Speicher zuzugreifen.",
        pt="Toque duas vezes para limpar. Use a ação Abrir Memória para acessar a memória protegida.",
        nl="Dubbeltik om te wissen. Gebruik de actie Open Geheugen om bij het beveiligde geheugen te komen.",
        ar="اضغط مرتين للمسح. استخدم إجراء فتح الذاكرة للوصول إلى الذاكرة المحمية.",
    )
    add("Unlock calculator memory", "Disguise: Face ID reason. Memory is the hidden vault.", es="Desbloquear la memoria de la calculadora", fr="Déverrouiller la mémoire de la calculatrice", de="Taschenrechner-Speicher entsperren", pt="Desbloquear a memória da calculadora", nl="Rekenmachinegeheugen ontgrendelen", ar="فتح ذاكرة الآلة الحاسبة")
    add("Scientific exponent", "EE key.", es="Exponente científico", fr="Exposant scientifique", de="Wissenschaftlicher Exponent", pt="Expoente científico", nl="Wetenschappelijke exponent", ar="أس علمي")
    add("Random number", "Rand key.", es="Número aleatorio", fr="Nombre aléatoire", de="Zufallszahl", pt="Número aleatório", nl="Willekeurig getal", ar="رقم عشوائي")
    add("Modulus", "mod key.", es="Módulo", fr="Modulo", de="Modulo", pt="Módulo", nl="Modulus", ar="باقي القسمة")
    add("C or open Memory", "Clear key when set up. Disguise.", es="C o abrir Memoria", fr="C ou ouvrir Mémoire", de="C oder Speicher öffnen", pt="C ou abrir Memória", nl="C of Geheugen openen", ar="C أو فتح الذاكرة")
    add("AC or set up Memory", "Clear key before setup. Disguise.", es="AC o configurar Memoria", fr="AC ou configurer Mémoire", de="AC oder Speicher einrichten", pt="AC ou configurar Memória", nl="AC of Geheugen instellen", ar="AC أو إعداد الذاكرة")


def media() -> None:
    add("Item options", "Media overflow menu.", es="Opciones del elemento", fr="Options de l’élément", de="Elementoptionen", pt="Opções do item", nl="Itemopties", ar="خيارات العنصر")
    add("Current item", "Media title group.", es="Elemento actual", fr="Élément actuel", de="Aktuelles Element", pt="Item atual", nl="Huidig item", ar="العنصر الحالي")
    add("Playback position", "Scrubber.", es="Posición de reproducción", fr="Position de lecture", de="Wiedergabeposition", pt="Posição de reprodução", nl="Afspeelpositie", ar="موضع التشغيل")
    add("Adjusts the current playback position.", "Scrubber hint.", es="Ajusta la posición de reproducción actual.", fr="Règle la position de lecture actuelle.", de="Passt die aktuelle Wiedergabeposition an.", pt="Ajusta a posição atual de reprodução.", nl="Past de huidige afspeelpositie aan.", ar="يضبط موضع التشغيل الحالي.")
    add("Shown", "Brightness slider visible.", es="Visible", fr="Affiché", de="Eingeblendet", pt="Visível", nl="Getoond", ar="ظاهر")
    add("Hidden", "Brightness slider hidden.", es="Oculto", fr="Masqué", de="Ausgeblendet", pt="Oculto", nl="Verborgen", ar="مخفي")
    add("Fit Video to Screen", "Letterbox toggle.", es="Ajustar vídeo a la pantalla", fr="Ajuster la vidéo à l’écran", de="Video an den Bildschirm anpassen", pt="Ajustar vídeo à tela", nl="Pas video aan scherm aan", ar="ملاءمة الفيديو مع الشاشة")
    add("Fill Screen", "Crop-to-fill toggle.", es="Llenar pantalla", fr="Remplir l’écran", de="Bildschirm füllen", pt="Preencher tela", nl="Vul het scherm", ar="ملء الشاشة")
    add("Previous item", "Pager / slideshow.", es="Elemento anterior", fr="Élément précédent", de="Vorheriges Element", pt="Item anterior", nl="Vorig item", ar="العنصر السابق")
    add("Next item", "Pager / slideshow.", es="Elemento siguiente", fr="Élément suivant", de="Nächstes Element", pt="Próximo item", nl="Volgend item", ar="العنصر التالي")
    add("Show controls", "Exit immersive.", es="Mostrar controles", fr="Afficher les commandes", de="Steuerung einblenden", pt="Mostrar controles", nl="Toon bediening", ar="إظهار عناصر التحكم")
    add("Hide controls", "Enter immersive.", es="Ocultar controles", fr="Masquer les commandes", de="Steuerung ausblenden", pt="Ocultar controles", nl="Verberg bediening", ar="إخفاء عناصر التحكم")
    add("Close slideshow", "Slideshow close.", es="Cerrar pase", fr="Fermer le diaporama", de="Diaschau schließen", pt="Fechar apresentação", nl="Sluit diavoorstelling", ar="إغلاق العرض")
    add("Slideshow position", "Slideshow counter.", es="Posición del pase", fr="Position du diaporama", de="Diaschau-Position", pt="Posição da apresentação", nl="Positie in diavoorstelling", ar="موضع العرض")
    add("Play slideshow", "Slideshow play.", es="Reproducir pase", fr="Lire le diaporama", de="Diaschau wiedergeben", pt="Reproduzir apresentação", nl="Speel diavoorstelling af", ar="تشغيل العرض")
    add("Pause slideshow", "Slideshow pause.", es="Pausar pase", fr="Mettre le diaporama en pause", de="Diaschau anhalten", pt="Pausar apresentação", nl="Pauzeer diavoorstelling", ar="إيقاف العرض مؤقتًا")
    add("Zoom in", "Image zoom action.", es="Acercar", fr="Zoomer", de="Vergrößern", pt="Ampliar", nl="Zoom in", ar="تكبير")
    add("Zoom out", "Image zoom action.", es="Alejar", fr="Dézoomer", de="Verkleinern", pt="Reduzir", nl="Zoom uit", ar="تصغير")
    add("Show or hide controls", "Tap-to-toggle chrome.", es="Mostrar u ocultar controles", fr="Afficher ou masquer les commandes", de="Steuerung ein- oder ausblenden", pt="Mostrar ou ocultar controles", nl="Toon of verberg bediening", ar="إظهار أو إخفاء عناصر التحكم")
    add("Display Hidden", "Screen-recording cover.", es="Pantalla oculta", fr="Affichage masqué", de="Anzeige ausgeblendet", pt="Tela oculta", nl="Weergave verborgen", ar="الشاشة مخفية")
    add("Audio, %@", "VoiceOver label for an audio item. %@ is the display name.", es="Audio, %@", fr="Audio, %@", de="Audio, %@", pt="Áudio, %@", nl="Audio, %@", ar="صوت، %@")


def metadata() -> None:
    add("Camera", "Metadata section.", es="Cámara", fr="Appareil photo", de="Kamera", pt="Câmera", nl="Camera", ar="الكاميرا")
    add("Device", "Metadata section.", es="Dispositivo", fr="Appareil", de="Gerät", pt="Dispositivo", nl="Apparaat", ar="الجهاز")
    add("Image", "Metadata section.", es="Imagen", fr="Image", de="Bild", pt="Imagem", nl="Afbeelding", ar="الصورة")
    add("Location", "Metadata section.", es="Ubicación", fr="Lieu", de="Ort", pt="Local", nl="Locatie", ar="الموقع")
    add("Details", "Metadata section.", es="Detalles", fr="Détails", de="Details", pt="Detalhes", nl="Details", ar="التفاصيل")
    add("Width", "Metadata field.", es="Ancho", fr="Largeur", de="Breite", pt="Largura", nl="Breedte", ar="العرض")
    add("Height", "Metadata field.", es="Alto", fr="Hauteur", de="Höhe", pt="Altura", nl="Hoogte", ar="الارتفاع")
    add("File size", "Metadata field.", es="Tamaño del archivo", fr="Taille du fichier", de="Dateigröße", pt="Tamanho do arquivo", nl="Bestandsgrootte", ar="حجم الملف")
    add("Duration", "Metadata field.", es="Duración", fr="Durée", de="Dauer", pt="Duração", nl="Duur", ar="المدة")
    add("Resolution", "Metadata field.", es="Resolución", fr="Résolution", de="Auflösung", pt="Resolução", nl="Resolutie", ar="الدقة")
    add("Frame rate", "Metadata field.", es="Frecuencia de fotogramas", fr="Cadence", de="Bildrate", pt="Taxa de quadros", nl="Beeldsnelheid", ar="معدل الإطارات")
    add("Taken", "Capture date.", es="Capturada", fr="Prise le", de="Aufgenommen", pt="Capturada", nl="Gemaakt", ar="التُقطت")
    add("Lens", "Metadata field.", es="Objetivo", fr="Objectif", de="Objektiv", pt="Lente", nl="Lens", ar="العدسة")
    add("Focal length", "Metadata field.", es="Distancia focal", fr="Focale", de="Brennweite", pt="Distância focal", nl="Brandpuntsafstand", ar="البعد البؤري")
    add("Aperture", "Metadata field.", es="Abertura", fr="Ouverture", de="Blende", pt="Abertura", nl="Diafragma", ar="فتحة العدسة")
    add("Exposure", "Metadata field.", es="Exposición", fr="Exposition", de="Belichtung", pt="Exposição", nl="Belichting", ar="التعريض")
    add("ISO", "Metadata field. Keep ISO.", es="ISO", fr="ISO", de="ISO", pt="ISO", nl="ISO", ar="ISO")
    add("Flash", "Metadata field.", es="Flash", fr="Flash", de="Blitz", pt="Flash", nl="Flits", ar="الفلاش")
    add("White balance", "Metadata field.", es="Balance de blancos", fr="Balance des blancs", de="Weißabgleich", pt="Balanço de branco", nl="Witbalans", ar="توازن الأبيض")
    add("Make", "Device maker.", es="Fabricante", fr="Marque", de="Hersteller", pt="Fabricante", nl="Merk", ar="الشركة")
    add("Model", "Device model.", es="Modelo", fr="Modèle", de="Modell", pt="Modelo", nl="Model", ar="الطراز")
    add("Software", "Metadata field.", es="Software", fr="Logiciel", de="Software", pt="Software", nl="Software", ar="البرنامج")
    add("Orientation", "Metadata field.", es="Orientación", fr="Orientation", de="Ausrichtung", pt="Orientação", nl="Oriëntatie", ar="الاتجاه")
    add("Color model", "Metadata field.", es="Modelo de color", fr="Modèle colorimétrique", de="Farbmodell", pt="Modelo de cor", nl="Kleurmodel", ar="نموذج اللون")
    add("DPI", "Metadata field. Keep DPI.", es="PPP", fr="DPI", de="DPI", pt="DPI", nl="DPI", ar="DPI")
    add("Coordinates", "GPS field.", es="Coordenadas", fr="Coordonnées", de="Koordinaten", pt="Coordenadas", nl="Coördinaten", ar="الإحداثيات")
    add("Altitude", "GPS field.", es="Altitud", fr="Altitude", de="Höhe", pt="Altitude", nl="Hoogte", ar="الارتفاع عن سطح البحر")
    add("Speed", "GPS field.", es="Velocidad", fr="Vitesse", de="Geschwindigkeit", pt="Velocidade", nl="Snelheid", ar="السرعة")
    add("Created", "Video creation date.", es="Creado", fr="Créé", de="Erstellt", pt="Criado", nl="Gemaakt", ar="أُنشئ")
    add("Artist", "Metadata field.", es="Artista", fr="Artiste", de="Interpret", pt="Artista", nl="Artiest", ar="الفنان")
    add("Description", "Metadata field.", es="Descripción", fr="Description", de="Beschreibung", pt="Descrição", nl="Beschrijving", ar="الوصف")
    add("Title", "Metadata field.", es="Título", fr="Titre", de="Titel", pt="Título", nl="Titel", ar="العنوان")
    add("Video bitrate", "Metadata field.", es="Tasa de bits de vídeo", fr="Débit vidéo", de="Videobitrate", pt="Taxa de bits de vídeo", nl="Videobitrate", ar="معدل بت الفيديو")
    add("Fired", "Flash fired.", es="Disparado", fr="Déclenché", de="Ausgelöst", pt="Disparado", nl="Afgegaan", ar="ومض")
    add("Did not fire", "Flash did not fire.", es="No disparado", fr="Non déclenché", de="Nicht ausgelöst", pt="Não disparou", nl="Niet afgegaan", ar="لم يومض")
    add("Auto", "White balance.", es="Automático", fr="Auto", de="Automatisch", pt="Automático", nl="Automatisch", ar="تلقائي")
    add("Manual", "White balance.", es="Manual", fr="Manuel", de="Manuell", pt="Manual", nl="Handmatig", ar="يدوي")
    add("Pages", "PDF metadata.", es="Páginas", fr="Pages", de="Seiten", pt="Páginas", nl="Pagina’s", ar="الصفحات")
    add("Author", "PDF metadata.", es="Autor", fr="Auteur", de="Autor", pt="Autor", nl="Auteur", ar="المؤلف")
    add("Document", "PDF section.", es="Documento", fr="Document", de="Dokument", pt="Documento", nl="Document", ar="المستند")
    add("Text", "Text-file section.", es="Texto", fr="Texte", de="Text", pt="Texto", nl="Tekst", ar="نص")
    add("Lines", "Text metadata.", es="Líneas", fr="Lignes", de="Zeilen", pt="Linhas", nl="Regels", ar="الأسطر")
    add("Characters", "Text metadata.", es="Caracteres", fr="Caractères", de="Zeichen", pt="Caracteres", nl="Tekens", ar="الأحرف")


def plurals() -> None:
    memory = "Disguise: Memory is the hidden vault, not a calculator register."
    add_plural(
        "Deleted %lld items from Memory.",
        memory,
        {
            "en": {"one": "Deleted %lld item from Memory.", "other": "Deleted %lld items from Memory."},
            "es": {"one": "Se eliminó %lld elemento de Memoria.", "other": "Se eliminaron %lld elementos de Memoria."},
            "fr": {"one": "%lld élément supprimé de Mémoire.", "other": "%lld éléments supprimés de Mémoire."},
            "de": {"one": "%lld Element aus Speicher gelöscht.", "other": "%lld Elemente aus Speicher gelöscht."},
            "pt-BR": {"one": "%lld item apagado da Memória.", "other": "%lld itens apagados da Memória."},
            "nl": {"one": "%lld item verwijderd uit Geheugen.", "other": "%lld items verwijderd uit Geheugen."},
            "ar": {
                "zero": "لم يُحذف أي عنصر من الذاكرة.",
                "one": "حُذف عنصر واحد من الذاكرة.",
                "two": "حُذف عنصران من الذاكرة.",
                "few": "حُذفت %lld عناصر من الذاكرة.",
                "many": "حُذف %lld عنصرًا من الذاكرة.",
                "other": "حُذف %lld عنصر من الذاكرة.",
            },
        },
    )
    add_plural(
        "Imported %lld audio files.",
        "Audio-only Files import success.",
        {
            "en": {"one": "Imported %lld audio file.", "other": "Imported %lld audio files."},
            "es": {"one": "Se importó %lld archivo de audio.", "other": "Se importaron %lld archivos de audio."},
            "fr": {"one": "%lld fichier audio importé.", "other": "%lld fichiers audio importés."},
            "de": {"one": "%lld Audiodatei importiert.", "other": "%lld Audiodateien importiert."},
            "pt-BR": {"one": "%lld arquivo de áudio importado.", "other": "%lld arquivos de áudio importados."},
            "nl": {"one": "%lld audiobestand geïmporteerd.", "other": "%lld audiobestanden geïmporteerd."},
            "ar": {
                "zero": "لم يُستورد أي ملف صوتي.",
                "one": "استُورد ملف صوتي واحد.",
                "two": "استُورد ملفان صوتيان.",
                "few": "استُوردت %lld ملفات صوتية.",
                "many": "استُورد %lld ملفًا صوتيًا.",
                "other": "استُورد %lld ملف صوتي.",
            },
        },
    )
    add_plural(
        "Imported %lld files.",
        "Import success.",
        {
            "en": {"one": "Imported %lld file.", "other": "Imported %lld files."},
            "es": {"one": "Se importó %lld archivo.", "other": "Se importaron %lld archivos."},
            "fr": {"one": "%lld fichier importé.", "other": "%lld fichiers importés."},
            "de": {"one": "%lld Datei importiert.", "other": "%lld Dateien importiert."},
            "pt-BR": {"one": "%lld arquivo importado.", "other": "%lld arquivos importados."},
            "nl": {"one": "%lld bestand geïmporteerd.", "other": "%lld bestanden geïmporteerd."},
            "ar": {
                "zero": "لم يُستورد أي ملف.",
                "one": "استُورد ملف واحد.",
                "two": "استُورد ملفان.",
                "few": "استُوردت %lld ملفات.",
                "many": "استُورد %lld ملفًا.",
                "other": "استُورد %lld ملف.",
            },
        },
    )
    add_plural(
        "Imported %lld items before the import was cancelled.",
        "Partial import after cancel.",
        {
            "en": {"one": "Imported %lld item before the import was cancelled.", "other": "Imported %lld items before the import was cancelled."},
            "es": {"one": "Se importó %lld elemento antes de cancelar la importación.", "other": "Se importaron %lld elementos antes de cancelar la importación."},
            "fr": {"one": "%lld élément importé avant l’annulation.", "other": "%lld éléments importés avant l’annulation."},
            "de": {"one": "%lld Element importiert, bevor der Import abgebrochen wurde.", "other": "%lld Elemente importiert, bevor der Import abgebrochen wurde."},
            "pt-BR": {"one": "%lld item importado antes de a importação ser cancelada.", "other": "%lld itens importados antes de a importação ser cancelada."},
            "nl": {"one": "%lld item geïmporteerd voordat het importeren werd geannuleerd.", "other": "%lld items geïmporteerd voordat het importeren werd geannuleerd."},
            "ar": {
                "zero": "لم يُستورد أي عنصر قبل إلغاء الاستيراد.",
                "one": "استُورد عنصر واحد قبل إلغاء الاستيراد.",
                "two": "استُورد عنصران قبل إلغاء الاستيراد.",
                "few": "استُوردت %lld عناصر قبل إلغاء الاستيراد.",
                "many": "استُورد %lld عنصرًا قبل إلغاء الاستيراد.",
                "other": "استُورد %lld عنصر قبل إلغاء الاستيراد.",
            },
        },
    )
    add_plural(
        "Added %lld items to Favourites.",
        "Bulk favourite on.",
        {
            "en": {"one": "Added %lld item to Favourites.", "other": "Added %lld items to Favourites."},
            "es": {"one": "Se añadió %lld elemento a Favoritos.", "other": "Se añadieron %lld elementos a Favoritos."},
            "fr": {"one": "%lld élément ajouté aux favoris.", "other": "%lld éléments ajoutés aux favoris."},
            "de": {"one": "%lld Element zu Favoriten hinzugefügt.", "other": "%lld Elemente zu Favoriten hinzugefügt."},
            "pt-BR": {"one": "%lld item adicionado aos Favoritos.", "other": "%lld itens adicionados aos Favoritos."},
            "nl": {"one": "%lld item toegevoegd aan Favorieten.", "other": "%lld items toegevoegd aan Favorieten."},
            "ar": {
                "zero": "لم يُضف أي عنصر إلى المفضلة.",
                "one": "أُضيف عنصر واحد إلى المفضلة.",
                "two": "أُضيف عنصران إلى المفضلة.",
                "few": "أُضيفت %lld عناصر إلى المفضلة.",
                "many": "أُضيف %lld عنصرًا إلى المفضلة.",
                "other": "أُضيف %lld عنصر إلى المفضلة.",
            },
        },
    )
    add_plural(
        "Removed %lld items from Favourites.",
        "Bulk favourite off.",
        {
            "en": {"one": "Removed %lld item from Favourites.", "other": "Removed %lld items from Favourites."},
            "es": {"one": "Se quitó %lld elemento de Favoritos.", "other": "Se quitaron %lld elementos de Favoritos."},
            "fr": {"one": "%lld élément retiré des favoris.", "other": "%lld éléments retirés des favoris."},
            "de": {"one": "%lld Element aus Favoriten entfernt.", "other": "%lld Elemente aus Favoriten entfernt."},
            "pt-BR": {"one": "%lld item removido dos Favoritos.", "other": "%lld itens removidos dos Favoritos."},
            "nl": {"one": "%lld item verwijderd uit Favorieten.", "other": "%lld items verwijderd uit Favorieten."},
            "ar": {
                "zero": "لم يُزل أي عنصر من المفضلة.",
                "one": "أُزيل عنصر واحد من المفضلة.",
                "two": "أُزيل عنصران من المفضلة.",
                "few": "أُزيلت %lld عناصر من المفضلة.",
                "many": "أُزيل %lld عنصرًا من المفضلة.",
                "other": "أُزيل %lld عنصر من المفضلة.",
            },
        },
    )
    add_count_name_plural(
        "Moved %lld items to %@.",
        "Bulk move. First is count, second is folder name.",
        {
            "en": "Moved %#@count@ to %#@name@.",
            "es": "%#@count@ a %#@name@.",
            "fr": "%#@count@ vers %#@name@.",
            "de": "%#@count@ nach %#@name@ bewegt.",
            "pt-BR": "%#@count@ para %#@name@.",
            "nl": "%#@count@ verplaatst naar %#@name@.",
            "ar": "%#@count@ إلى %#@name@.",
        },
        {
            "en": {"one": "%arg item", "other": "%arg items"},
            "es": {"one": "Se movió %arg elemento", "other": "Se movieron %arg elementos"},
            "fr": {"one": "%arg élément déplacé", "other": "%arg éléments déplacés"},
            "de": {"one": "%arg Element", "other": "%arg Elemente"},
            "pt-BR": {"one": "%arg item movido", "other": "%arg itens movidos"},
            "nl": {"one": "%arg item", "other": "%arg items"},
            "ar": {
                "zero": "لم يُنقل أي عنصر",
                "one": "نُقل عنصر واحد",
                "two": "نُقل عنصران",
                "few": "نُقلت %arg عناصر",
                "many": "نُقل %arg عنصرًا",
                "other": "نُقل %arg عنصر",
            },
        },
    )
    add(
        "%lld of %lld",
        "Position counter. Positional specifiers: Xcode cannot infer two %lld plurals.",
        en="%1$lld of %2$lld",
        es="%1$lld de %2$lld",
        fr="%1$lld sur %2$lld",
        de="%1$lld von %2$lld",
        pt="%1$lld de %2$lld",
        nl="%1$lld van %2$lld",
        ar="%1$lld من %2$lld",
    )
    add_plural(
        "Too many attempts. Try again in %lld seconds.",
        "SecurityError.rateLimited. New wording.",
        {
            "en": {"one": "Too many attempts. Try again in %lld second.", "other": "Too many attempts. Try again in %lld seconds."},
            "es": {"one": "Demasiados intentos. Vuelve a intentarlo en %lld segundo.", "other": "Demasiados intentos. Vuelve a intentarlo en %lld segundos."},
            "fr": {"one": "Trop de tentatives. Réessayez dans %lld seconde.", "other": "Trop de tentatives. Réessayez dans %lld secondes."},
            "de": {"one": "Zu viele Versuche. Versuche es in %lld Sekunde erneut.", "other": "Zu viele Versuche. Versuche es in %lld Sekunden erneut."},
            "pt-BR": {"one": "Tentativas demais. Tente de novo em %lld segundo.", "other": "Tentativas demais. Tente de novo em %lld segundos."},
            "nl": {"one": "Te veel pogingen. Probeer opnieuw over %lld seconde.", "other": "Te veel pogingen. Probeer opnieuw over %lld seconden."},
            "ar": {
                "zero": "محاولات كثيرة جدًا. أعد المحاولة خلال %lld ثانية.",
                "one": "محاولات كثيرة جدًا. أعد المحاولة خلال ثانية واحدة.",
                "two": "محاولات كثيرة جدًا. أعد المحاولة خلال ثانيتين.",
                "few": "محاولات كثيرة جدًا. أعد المحاولة خلال %lld ثوانٍ.",
                "many": "محاولات كثيرة جدًا. أعد المحاولة خلال %lld ثانية.",
                "other": "محاولات كثيرة جدًا. أعد المحاولة خلال %lld ثانية.",
            },
        },
    )
    add_plural(
        "Skip forward %lld seconds",
        "Video skip. No period; matches VoiceOver label.",
        {
            "en": {"one": "Skip forward %lld second", "other": "Skip forward %lld seconds"},
            "es": {"one": "Avanzar %lld segundo", "other": "Avanzar %lld segundos"},
            "fr": {"one": "Avancer de %lld seconde", "other": "Avancer de %lld secondes"},
            "de": {"one": "%lld Sekunde vorspringen", "other": "%lld Sekunden vorspringen"},
            "pt-BR": {"one": "Avançar %lld segundo", "other": "Avançar %lld segundos"},
            "nl": {"one": "%lld seconde vooruit", "other": "%lld seconden vooruit"},
            "ar": {
                "zero": "تقديم %lld ثانية",
                "one": "تقديم ثانية واحدة",
                "two": "تقديم ثانيتين",
                "few": "تقديم %lld ثوانٍ",
                "many": "تقديم %lld ثانية",
                "other": "تقديم %lld ثانية",
            },
        },
    )
    add_plural(
        "Skip back %lld seconds",
        "Video skip. No period; matches VoiceOver label.",
        {
            "en": {"one": "Skip back %lld second", "other": "Skip back %lld seconds"},
            "es": {"one": "Retroceder %lld segundo", "other": "Retroceder %lld segundos"},
            "fr": {"one": "Reculer de %lld seconde", "other": "Reculer de %lld secondes"},
            "de": {"one": "%lld Sekunde zurückspringen", "other": "%lld Sekunden zurückspringen"},
            "pt-BR": {"one": "Voltar %lld segundo", "other": "Voltar %lld segundos"},
            "nl": {"one": "%lld seconde terug", "other": "%lld seconden terug"},
            "ar": {
                "zero": "ترجيع %lld ثانية",
                "one": "ترجيع ثانية واحدة",
                "two": "ترجيع ثانيتين",
                "few": "ترجيع %lld ثوانٍ",
                "many": "ترجيع %lld ثانية",
                "other": "ترجيع %lld ثانية",
            },
        },
    )
    add_plural(
        "Imported %lld audio files before the import was cancelled.",
        "Partial audio Files import after cancel.",
        {
            "en": {"one": "Imported %lld audio file before the import was cancelled.", "other": "Imported %lld audio files before the import was cancelled."},
            "es": {"one": "Se importó %lld archivo de audio antes de cancelar la importación.", "other": "Se importaron %lld archivos de audio antes de cancelar la importación."},
            "fr": {"one": "%lld fichier audio importé avant l’annulation.", "other": "%lld fichiers audio importés avant l’annulation."},
            "de": {"one": "%lld Audiodatei importiert, bevor der Import abgebrochen wurde.", "other": "%lld Audiodateien importiert, bevor der Import abgebrochen wurde."},
            "pt-BR": {"one": "%lld arquivo de áudio importado antes de a importação ser cancelada.", "other": "%lld arquivos de áudio importados antes de a importação ser cancelada."},
            "nl": {"one": "%lld audiobestand geïmporteerd voordat het importeren werd geannuleerd.", "other": "%lld audiobestanden geïmporteerd voordat het importeren werd geannuleerd."},
            "ar": {
                "zero": "لم يُستورد أي ملف صوتي قبل إلغاء الاستيراد.",
                "one": "استُورد ملف صوتي واحد قبل إلغاء الاستيراد.",
                "two": "استُورد ملفان صوتيان قبل إلغاء الاستيراد.",
                "few": "استُوردت %lld ملفات صوتية قبل إلغاء الاستيراد.",
                "many": "استُورد %lld ملفًا صوتيًا قبل إلغاء الاستيراد.",
                "other": "استُورد %lld ملف صوتي قبل إلغاء الاستيراد.",
            },
        },
    )
    add_plural(
        "Imported %lld files before the import was cancelled.",
        "Partial file import after cancel.",
        {
            "en": {"one": "Imported %lld file before the import was cancelled.", "other": "Imported %lld files before the import was cancelled."},
            "es": {"one": "Se importó %lld archivo antes de cancelar la importación.", "other": "Se importaron %lld archivos antes de cancelar la importación."},
            "fr": {"one": "%lld fichier importé avant l’annulation.", "other": "%lld fichiers importés avant l’annulation."},
            "de": {"one": "%lld Datei importiert, bevor der Import abgebrochen wurde.", "other": "%lld Dateien importiert, bevor der Import abgebrochen wurde."},
            "pt-BR": {"one": "%lld arquivo importado antes de a importação ser cancelada.", "other": "%lld arquivos importados antes de a importação ser cancelada."},
            "nl": {"one": "%lld bestand geïmporteerd voordat het importeren werd geannuleerd.", "other": "%lld bestanden geïmporteerd voordat het importeren werd geannuleerd."},
            "ar": {
                "zero": "لم يُستورد أي ملف قبل إلغاء الاستيراد.",
                "one": "استُورد ملف واحد قبل إلغاء الاستيراد.",
                "two": "استُورد ملفان قبل إلغاء الاستيراد.",
                "few": "استُوردت %lld ملفات قبل إلغاء الاستيراد.",
                "many": "استُورد %lld ملفًا قبل إلغاء الاستيراد.",
                "other": "استُورد %lld ملف قبل إلغاء الاستيراد.",
            },
        },
    )
    add_plural(
        "Imported %lld items. Some selected items could not be imported.",
        "Partial item import.",
        {
            "en": {"one": "Imported %lld item. Some selected items could not be imported.", "other": "Imported %lld items. Some selected items could not be imported."},
            "es": {"one": "Se importó %lld elemento. Algunos de los seleccionados no se pudieron importar.", "other": "Se importaron %lld elementos. Algunos de los seleccionados no se pudieron importar."},
            "fr": {"one": "%lld élément importé. Certains éléments sélectionnés n’ont pas pu l’être.", "other": "%lld éléments importés. Certains éléments sélectionnés n’ont pas pu l’être."},
            "de": {"one": "%lld Element importiert. Einige ausgewählte Elemente konnten nicht importiert werden.", "other": "%lld Elemente importiert. Einige ausgewählte Elemente konnten nicht importiert werden."},
            "pt-BR": {"one": "%lld item importado. Alguns itens selecionados não puderam ser importados.", "other": "%lld itens importados. Alguns itens selecionados não puderam ser importados."},
            "nl": {"one": "%lld item geïmporteerd. Sommige geselecteerde items konden niet worden geïmporteerd.", "other": "%lld items geïmporteerd. Sommige geselecteerde items konden niet worden geïmporteerd."},
            "ar": {
                "zero": "لم يُستورد أي عنصر. تعذّر استيراد بعض العناصر المحددة.",
                "one": "استُورد عنصر واحد. تعذّر استيراد بعض العناصر المحددة.",
                "two": "استُورد عنصران. تعذّر استيراد بعض العناصر المحددة.",
                "few": "استُوردت %lld عناصر. تعذّر استيراد بعض العناصر المحددة.",
                "many": "استُورد %lld عنصرًا. تعذّر استيراد بعض العناصر المحددة.",
                "other": "استُورد %lld عنصر. تعذّر استيراد بعض العناصر المحددة.",
            },
        },
    )
    add_plural(
        "Imported %lld audio files. Some selected files could not be imported.",
        "Partial audio Files import.",
        {
            "en": {"one": "Imported %lld audio file. Some selected files could not be imported.", "other": "Imported %lld audio files. Some selected files could not be imported."},
            "es": {"one": "Se importó %lld archivo de audio. Algunos de los seleccionados no se pudieron importar.", "other": "Se importaron %lld archivos de audio. Algunos de los seleccionados no se pudieron importar."},
            "fr": {"one": "%lld fichier audio importé. Certains fichiers sélectionnés n’ont pas pu l’être.", "other": "%lld fichiers audio importés. Certains fichiers sélectionnés n’ont pas pu l’être."},
            "de": {"one": "%lld Audiodatei importiert. Einige ausgewählte Dateien konnten nicht importiert werden.", "other": "%lld Audiodateien importiert. Einige ausgewählte Dateien konnten nicht importiert werden."},
            "pt-BR": {"one": "%lld arquivo de áudio importado. Alguns arquivos selecionados não puderam ser importados.", "other": "%lld arquivos de áudio importados. Alguns arquivos selecionados não puderam ser importados."},
            "nl": {"one": "%lld audiobestand geïmporteerd. Sommige geselecteerde bestanden konden niet worden geïmporteerd.", "other": "%lld audiobestanden geïmporteerd. Sommige geselecteerde bestanden konden niet worden geïmporteerd."},
            "ar": {
                "zero": "لم يُستورد أي ملف صوتي. تعذّر استيراد بعض الملفات المحددة.",
                "one": "استُورد ملف صوتي واحد. تعذّر استيراد بعض الملفات المحددة.",
                "two": "استُورد ملفان صوتيان. تعذّر استيراد بعض الملفات المحددة.",
                "few": "استُوردت %lld ملفات صوتية. تعذّر استيراد بعض الملفات المحددة.",
                "many": "استُورد %lld ملفًا صوتيًا. تعذّر استيراد بعض الملفات المحددة.",
                "other": "استُورد %lld ملف صوتي. تعذّر استيراد بعض الملفات المحددة.",
            },
        },
    )
    add_plural(
        "Imported %lld files. Some selected files could not be imported.",
        "Partial file import.",
        {
            "en": {"one": "Imported %lld file. Some selected files could not be imported.", "other": "Imported %lld files. Some selected files could not be imported."},
            "es": {"one": "Se importó %lld archivo. Algunos de los seleccionados no se pudieron importar.", "other": "Se importaron %lld archivos. Algunos de los seleccionados no se pudieron importar."},
            "fr": {"one": "%lld fichier importé. Certains fichiers sélectionnés n’ont pas pu l’être.", "other": "%lld fichiers importés. Certains fichiers sélectionnés n’ont pas pu l’être."},
            "de": {"one": "%lld Datei importiert. Einige ausgewählte Dateien konnten nicht importiert werden.", "other": "%lld Dateien importiert. Einige ausgewählte Dateien konnten nicht importiert werden."},
            "pt-BR": {"one": "%lld arquivo importado. Alguns arquivos selecionados não puderam ser importados.", "other": "%lld arquivos importados. Alguns arquivos selecionados não puderam ser importados."},
            "nl": {"one": "%lld bestand geïmporteerd. Sommige geselecteerde bestanden konden niet worden geïmporteerd.", "other": "%lld bestanden geïmporteerd. Sommige geselecteerde bestanden konden niet worden geïmporteerd."},
            "ar": {
                "zero": "لم يُستورد أي ملف. تعذّر استيراد بعض الملفات المحددة.",
                "one": "استُورد ملف واحد. تعذّر استيراد بعض الملفات المحددة.",
                "two": "استُورد ملفان. تعذّر استيراد بعض الملفات المحددة.",
                "few": "استُوردت %lld ملفات. تعذّر استيراد بعض الملفات المحددة.",
                "many": "استُورد %lld ملفًا. تعذّر استيراد بعض الملفات المحددة.",
                "other": "استُورد %lld ملف. تعذّر استيراد بعض الملفات المحددة.",
            },
        },
    )
    add_plural(
        "Deleted %lld originals from Files.",
        "Originals deleted in Files.",
        {
            "en": {"one": "Deleted %lld original from Files.", "other": "Deleted %lld originals from Files."},
            "es": {"one": "Se eliminó %lld original de Archivos.", "other": "Se eliminaron %lld originales de Archivos."},
            "fr": {"one": "%lld original supprimé de Fichiers.", "other": "%lld originaux supprimés de Fichiers."},
            "de": {"one": "%lld Original aus Dateien gelöscht.", "other": "%lld Originale aus Dateien gelöscht."},
            "pt-BR": {"one": "%lld original apagado de Arquivos.", "other": "%lld originais apagados de Arquivos."},
            "nl": {"one": "%lld origineel verwijderd uit Bestanden.", "other": "%lld originelen verwijderd uit Bestanden."},
            "ar": {
                "zero": "لم يُحذف أي أصل من الملفات.",
                "one": "حُذف أصل واحد من الملفات.",
                "two": "حُذف أصلان من الملفات.",
                "few": "حُذفت %lld أصول من الملفات.",
                "many": "حُذف %lld أصلًا من الملفات.",
                "other": "حُذف %lld أصل من الملفات.",
            },
        },
    )
    add_plural(
        "Removed %lld items from their folders.",
        "Bulk unfile.",
        {
            "en": {"one": "Removed %lld item from its folder.", "other": "Removed %lld items from their folders."},
            "es": {"one": "Se quitó %lld elemento de su carpeta.", "other": "Se quitaron %lld elementos de sus carpetas."},
            "fr": {"one": "%lld élément retiré de son dossier.", "other": "%lld éléments retirés de leurs dossiers."},
            "de": {"one": "%lld Element aus seinem Ordner entfernt.", "other": "%lld Elemente aus ihren Ordnern entfernt."},
            "pt-BR": {"one": "%lld item removido da pasta.", "other": "%lld itens removidos das pastas."},
            "nl": {"one": "%lld item uit de map verwijderd.", "other": "%lld items uit hun mappen verwijderd."},
            "ar": {
                "zero": "لم يُزل أي عنصر من مجلداته.",
                "one": "أُزيل عنصر واحد من مجلده.",
                "two": "أُزيل عنصران من مجلداتهما.",
                "few": "أُزيلت %lld عناصر من مجلداتها.",
                "many": "أُزيل %lld عنصرًا من مجلداتها.",
                "other": "أُزيل %lld عنصر من مجلداتها.",
            },
        },
    )
    add_plural(
        "Hidden %lld items from All and Favourites.",
        "Bulk hide.",
        {
            "en": {"one": "Hidden %lld item from All and Favourites.", "other": "Hidden %lld items from All and Favourites."},
            "es": {"one": "Se ocultó %lld elemento de Todo y Favoritos.", "other": "Se ocultaron %lld elementos de Todo y Favoritos."},
            "fr": {"one": "%lld élément masqué dans Tout et Favoris.", "other": "%lld éléments masqués dans Tout et Favoris."},
            "de": {"one": "%lld Element in Alle und Favoriten ausgeblendet.", "other": "%lld Elemente in Alle und Favoriten ausgeblendet."},
            "pt-BR": {"one": "%lld item ocultado em Tudo e Favoritos.", "other": "%lld itens ocultados em Tudo e Favoritos."},
            "nl": {"one": "%lld item verborgen in Alles en Favorieten.", "other": "%lld items verborgen in Alles en Favorieten."},
            "ar": {
                "zero": "لم يُخفَ أي عنصر من الكل والمفضلة.",
                "one": "أُخفي عنصر واحد من الكل والمفضلة.",
                "two": "أُخفي عنصران من الكل والمفضلة.",
                "few": "أُخفيت %lld عناصر من الكل والمفضلة.",
                "many": "أُخفي %lld عنصرًا من الكل والمفضلة.",
                "other": "أُخفي %lld عنصر من الكل والمفضلة.",
            },
        },
    )
    add_plural(
        "Shown %lld items in All and Favourites.",
        "Bulk unhide.",
        {
            "en": {"one": "Shown %lld item in All and Favourites.", "other": "Shown %lld items in All and Favourites."},
            "es": {"one": "Se mostró %lld elemento en Todo y Favoritos.", "other": "Se mostraron %lld elementos en Todo y Favoritos."},
            "fr": {"one": "%lld élément affiché dans Tout et Favoris.", "other": "%lld éléments affichés dans Tout et Favoris."},
            "de": {"one": "%lld Element in Alle und Favoriten eingeblendet.", "other": "%lld Elemente in Alle und Favoriten eingeblendet."},
            "pt-BR": {"one": "%lld item exibido em Tudo e Favoritos.", "other": "%lld itens exibidos em Tudo e Favoritos."},
            "nl": {"one": "%lld item getoond in Alles en Favorieten.", "other": "%lld items getoond in Alles en Favorieten."},
            "ar": {
                "zero": "لم يُعرض أي عنصر في الكل والمفضلة.",
                "one": "أُظهر عنصر واحد في الكل والمفضلة.",
                "two": "أُظهر عنصران في الكل والمفضلة.",
                "few": "أُظهرت %lld عناصر في الكل والمفضلة.",
                "many": "أُظهر %lld عنصرًا في الكل والمفضلة.",
                "other": "أُظهر %lld عنصر في الكل والمفضلة.",
            },
        },
    )
    add_plural(
        "Folder deleted. %lld items kept in Memory.",
        memory,
        {
            "en": {"one": "Folder deleted. %lld item kept in Memory.", "other": "Folder deleted. %lld items kept in Memory."},
            "es": {"one": "Carpeta eliminada. Se conservó %lld elemento en Memoria.", "other": "Carpeta eliminada. Se conservaron %lld elementos en Memoria."},
            "fr": {"one": "Dossier supprimé. %lld élément conservé dans Mémoire.", "other": "Dossier supprimé. %lld éléments conservés dans Mémoire."},
            "de": {"one": "Ordner gelöscht. %lld Element in Speicher behalten.", "other": "Ordner gelöscht. %lld Elemente in Speicher behalten."},
            "pt-BR": {"one": "Pasta apagada. %lld item mantido na Memória.", "other": "Pasta apagada. %lld itens mantidos na Memória."},
            "nl": {"one": "Map verwijderd. %lld item bewaard in Geheugen.", "other": "Map verwijderd. %lld items bewaard in Geheugen."},
            "ar": {
                "zero": "حُذف المجلد. لم يُبقَ أي عنصر في الذاكرة.",
                "one": "حُذف المجلد. أُبقي عنصر واحد في الذاكرة.",
                "two": "حُذف المجلد. أُبقي عنصران في الذاكرة.",
                "few": "حُذف المجلد. أُبقيت %lld عناصر في الذاكرة.",
                "many": "حُذف المجلد. أُبقي %lld عنصرًا في الذاكرة.",
                "other": "حُذف المجلد. أُبقي %lld عنصر في الذاكرة.",
            },
        },
    )
    add_count_name_plural(
        "Folder deleted. %lld items moved to %@.",
        "Folder deleted and contents moved.",
        {
            "en": "Folder deleted. %#@count@ moved to %#@name@.",
            "es": "Carpeta eliminada. %#@count@ a %#@name@.",
            "fr": "Dossier supprimé. %#@count@ vers %#@name@.",
            "de": "Ordner gelöscht. %#@count@ nach %#@name@ bewegt.",
            "pt-BR": "Pasta apagada. %#@count@ para %#@name@.",
            "nl": "Map verwijderd. %#@count@ verplaatst naar %#@name@.",
            "ar": "حُذف المجلد. %#@count@ إلى %#@name@.",
        },
        {
            "en": {"one": "%arg item", "other": "%arg items"},
            "es": {"one": "Se movió %arg elemento", "other": "Se movieron %arg elementos"},
            "fr": {"one": "%arg élément déplacé", "other": "%arg éléments déplacés"},
            "de": {"one": "%arg Element", "other": "%arg Elemente"},
            "pt-BR": {"one": "%arg item movido", "other": "%arg itens movidos"},
            "nl": {"one": "%arg item", "other": "%arg items"},
            "ar": {
                "zero": "لم يُنقل أي عنصر",
                "one": "نُقل عنصر واحد",
                "two": "نُقل عنصران",
                "few": "نُقلت %arg عناصر",
                "many": "نُقل %arg عنصرًا",
                "other": "نُقل %arg عنصر",
            },
        },
    )
    add_plural(
        "Folder deleted. %lld items restored to Photos.",
        "Folder deleted and contents restored.",
        {
            "en": {"one": "Folder deleted. %lld item restored to Photos.", "other": "Folder deleted. %lld items restored to Photos."},
            "es": {"one": "Carpeta eliminada. Se restauró %lld elemento en Fotos.", "other": "Carpeta eliminada. Se restauraron %lld elementos en Fotos."},
            "fr": {"one": "Dossier supprimé. %lld élément restauré dans Photos.", "other": "Dossier supprimé. %lld éléments restaurés dans Photos."},
            "de": {"one": "Ordner gelöscht. %lld Element in Fotos wiederhergestellt.", "other": "Ordner gelöscht. %lld Elemente in Fotos wiederhergestellt."},
            "pt-BR": {"one": "Pasta apagada. %lld item restaurado em Fotos.", "other": "Pasta apagada. %lld itens restaurados em Fotos."},
            "nl": {"one": "Map verwijderd. %lld item teruggezet naar Foto’s.", "other": "Map verwijderd. %lld items teruggezet naar Foto’s."},
            "ar": {
                "zero": "حُذف المجلد. لم تُستعد أي عناصر إلى الصور.",
                "one": "حُذف المجلد. استُعيد عنصر واحد إلى الصور.",
                "two": "حُذف المجلد. استُعيد عنصران إلى الصور.",
                "few": "حُذف المجلد. استُعيدت %lld عناصر إلى الصور.",
                "many": "حُذف المجلد. استُعيد %lld عنصرًا إلى الصور.",
                "other": "حُذف المجلد. استُعيد %lld عنصر إلى الصور.",
            },
        },
    )
    add_plural(
        "Folder and %lld items deleted.",
        "Folder and contents deleted.",
        {
            "en": {"one": "Folder and %lld item deleted.", "other": "Folder and %lld items deleted."},
            "es": {"one": "Carpeta y %lld elemento eliminados.", "other": "Carpeta y %lld elementos eliminados."},
            "fr": {"one": "Dossier et %lld élément supprimés.", "other": "Dossier et %lld éléments supprimés."},
            "de": {"one": "Ordner und %lld Element gelöscht.", "other": "Ordner und %lld Elemente gelöscht."},
            "pt-BR": {"one": "Pasta e %lld item apagados.", "other": "Pasta e %lld itens apagados."},
            "nl": {"one": "Map en %lld item verwijderd.", "other": "Map en %lld items verwijderd."},
            "ar": {
                "zero": "حُذف المجلد ولم يُحذف أي عنصر.",
                "one": "حُذف المجلد وعنصر واحد.",
                "two": "حُذف المجلد وعنصران.",
                "few": "حُذف المجلد و%lld عناصر.",
                "many": "حُذف المجلد و%lld عنصرًا.",
                "other": "حُذف المجلد و%lld عنصر.",
            },
        },
    )
    add_plural(
        "%lld items restored to Photos and removed from Memory.",
        memory,
        {
            "en": {"one": "%lld item restored to Photos and removed from Memory.", "other": "%lld items restored to Photos and removed from Memory."},
            "es": {"one": "Se restauró %lld elemento en Fotos y se quitó de Memoria.", "other": "Se restauraron %lld elementos en Fotos y se quitaron de Memoria."},
            "fr": {"one": "%lld élément restauré dans Photos et retiré de Mémoire.", "other": "%lld éléments restaurés dans Photos et retirés de Mémoire."},
            "de": {"one": "%lld Element in Fotos wiederhergestellt und aus Speicher entfernt.", "other": "%lld Elemente in Fotos wiederhergestellt und aus Speicher entfernt."},
            "pt-BR": {"one": "%lld item restaurado em Fotos e removido da Memória.", "other": "%lld itens restaurados em Fotos e removidos da Memória."},
            "nl": {"one": "%lld item teruggezet naar Foto’s en verwijderd uit Geheugen.", "other": "%lld items teruggezet naar Foto’s en verwijderd uit Geheugen."},
            "ar": {
                "zero": "لم تُستعد أي عناصر إلى الصور ولم تُزل من الذاكرة.",
                "one": "استُعيد عنصر واحد إلى الصور وأُزيل من الذاكرة.",
                "two": "استُعيد عنصران إلى الصور وأُزيلا من الذاكرة.",
                "few": "استُعيدت %lld عناصر إلى الصور وأُزيلت من الذاكرة.",
                "many": "استُعيد %lld عنصرًا إلى الصور وأُزيلت من الذاكرة.",
                "other": "استُعيد %lld عنصر إلى الصور وأُزيلت من الذاكرة.",
            },
        },
    )
    add_plural(
        "%lld items saved to Photos.",
        "Bulk save to Photos.",
        {
            "en": {"one": "%lld item saved to Photos.", "other": "%lld items saved to Photos."},
            "es": {"one": "Se guardó %lld elemento en Fotos.", "other": "Se guardaron %lld elementos en Fotos."},
            "fr": {"one": "%lld élément enregistré dans Photos.", "other": "%lld éléments enregistrés dans Photos."},
            "de": {"one": "%lld Element in Fotos gesichert.", "other": "%lld Elemente in Fotos gesichert."},
            "pt-BR": {"one": "%lld item salvo em Fotos.", "other": "%lld itens salvos em Fotos."},
            "nl": {"one": "%lld item bewaard in Foto’s.", "other": "%lld items bewaard in Foto’s."},
            "ar": {
                "zero": "لم يُحفظ أي عنصر في الصور.",
                "one": "حُفظ عنصر واحد في الصور.",
                "two": "حُفظ عنصران في الصور.",
                "few": "حُفظت %lld عناصر في الصور.",
                "many": "حُفظ %lld عنصرًا في الصور.",
                "other": "حُفظ %lld عنصر في الصور.",
            },
        },
    )
    add(
        "%lld of %lld items restored to Photos and removed from Memory. The remaining items could not be processed.",
        memory,
        en="%1$lld of %2$lld items restored to Photos and removed from Memory. The remaining items could not be processed.",
        es="Se restauraron %1$lld de %2$lld elementos en Fotos y se quitaron de Memoria. No se pudieron procesar los restantes.",
        fr="%1$lld éléments sur %2$lld restaurés dans Photos et retirés de Mémoire. Les autres n’ont pas pu être traités.",
        de="%1$lld von %2$lld Elementen in Fotos wiederhergestellt und aus Speicher entfernt. Die übrigen konnten nicht verarbeitet werden.",
        pt="%1$lld de %2$lld itens restaurados em Fotos e removidos da Memória. Os restantes não puderam ser processados.",
        nl="%1$lld van %2$lld items teruggezet naar Foto’s en verwijderd uit Geheugen. De overige items konden niet worden verwerkt.",
        ar="استُعيد %1$lld من %2$lld عنصر إلى الصور وأُزيلت من الذاكرة. تعذّر معالجة البقية.",
    )
    add(
        "%lld of %lld items saved to Photos. The remaining items could not be processed.",
        "Partial save to Photos.",
        en="%1$lld of %2$lld items saved to Photos. The remaining items could not be processed.",
        es="Se guardaron %1$lld de %2$lld elementos en Fotos. No se pudieron procesar los restantes.",
        fr="%1$lld éléments sur %2$lld enregistrés dans Photos. Les autres n’ont pas pu être traités.",
        de="%1$lld von %2$lld Elementen in Fotos gesichert. Die übrigen konnten nicht verarbeitet werden.",
        pt="%1$lld de %2$lld itens salvos em Fotos. Os restantes não puderam ser processados.",
        nl="%1$lld van %2$lld items bewaard in Foto’s. De overige items konden niet worden verwerkt.",
        ar="حُفظ %1$lld من %2$lld عنصر في الصور. تعذّر معالجة البقية.",
    )
    add(
        "Operation partially completed: %lld of %lld items processed. Try again for the remaining items.",
        "Partial folder operation.",
        en="Operation partially completed: %1$lld of %2$lld items processed. Try again for the remaining items.",
        es="Operación incompleta: se procesaron %1$lld de %2$lld elementos. Inténtalo de nuevo con los restantes.",
        fr="Opération partielle : %1$lld éléments sur %2$lld traités. Réessayez pour le reste.",
        de="Vorgang teilweise abgeschlossen: %1$lld von %2$lld Elementen verarbeitet. Versuche es für die übrigen erneut.",
        pt="Operação parcial: %1$lld de %2$lld itens processados. Tente de novo com os restantes.",
        nl="Bewerking deels voltooid: %1$lld van %2$lld items verwerkt. Probeer de overige items opnieuw.",
        ar="اكتمل الإجراء جزئيًا: عولج %1$lld من %2$lld عنصر. أعد المحاولة للبقية.",
    )
    add(
        "Deleted %lld of %lld. Delete the rest in the Files app — Calc isn’t allowed to modify where they’re stored.",
        "Calc stays untranslated.",
        en="Deleted %1$lld of %2$lld. Delete the rest in the Files app — Calc isn’t allowed to modify where they’re stored.",
        es="Se eliminaron %1$lld de %2$lld. Elimina el resto en la app Archivos: Calc no puede modificar ese destino.",
        fr="%1$lld sur %2$lld supprimés. Supprimez le reste dans l’app Fichiers — Calc n’est pas autorisé à modifier cet emplacement.",
        de="%1$lld von %2$lld gelöscht. Lösche den Rest in der Dateien-App — Calc darf den Speicherort nicht ändern.",
        pt="Apagados %1$lld de %2$lld. Apague o restante no app Arquivos — o Calc não pode alterar esse local.",
        nl="%1$lld van %2$lld verwijderd. Verwijder de rest in de Bestanden-app — Calc mag die locatie niet wijzigen.",
        ar="حُذف %1$lld من %2$lld. احذف البقية في تطبيق الملفات — لا يُسمح لـ Calc بتعديل مكان تخزينها.",
    )


def validate() -> None:
    for key, entry in strings.items():
        locs = entry["localizations"]
        missing = [loc for loc in LOCALES if loc not in locs]
        if missing:
            raise SystemExit(f"Missing locales for {key!r}: {missing}")
        for loc, payload in locs.items():
            if "stringUnit" in payload:
                value = payload["stringUnit"]["value"]
                if not isinstance(value, str) or not value:
                    raise SystemExit(f"Empty value for {key!r} ({loc})")
            elif "variations" in payload:
                cats = payload["variations"]["plural"]
                needed = AR_PLURAL if loc == "ar" else WESTERN_PLURAL
                absent = [c for c in needed if c not in cats]
                if absent:
                    raise SystemExit(f"Plural {key!r} {loc} missing {absent}")
            elif "substitutions" in payload:
                if "stringUnit" not in payload:
                    raise SystemExit(f"Substitution {key!r} {loc} missing stringUnit")
            else:
                raise SystemExit(f"Bad localization payload for {key!r} ({loc})")


def escape_strings_value(value: str) -> str:
    return value.replace("\\", "\\\\").replace('"', '\\"').replace("\n", "\\n")


def write_strings_file(path: Path, pairs: dict[str, str]) -> None:
    lines = [
        f'"{escape_strings_value(key)}" = "{escape_strings_value(value)}";\n'
        for key, value in sorted(pairs.items())
    ]
    path.write_text("".join(lines), encoding="utf-8")


def substitution_placeholder(specifier: str) -> str:
    return "%@" if specifier == "@" else f"%{specifier}"


def expand_arg_token(value: str, specifier: str) -> str:
    return value.replace("%arg", substitution_placeholder(specifier))


def stringsdict_entry_from_plural(loc_payload: dict) -> dict:
    variants = loc_payload["variations"]["plural"]
    count = {
        "NSStringFormatSpecTypeKey": "NSStringPluralRuleType",
        "NSStringFormatValueTypeKey": "lld",
    }
    for cat, payload in variants.items():
        count[cat] = payload["stringUnit"]["value"]
    return {
        "NSStringLocalizedFormatKey": "%#@count@",
        "count": count,
    }


def stringsdict_entry_from_substitutions(loc_payload: dict) -> dict:
    entry: dict = {
        "NSStringLocalizedFormatKey": loc_payload["stringUnit"]["value"],
    }
    for name, sub in loc_payload["substitutions"].items():
        specifier = sub["formatSpecifier"]
        variable = {
            "NSStringFormatSpecTypeKey": "NSStringPluralRuleType",
            "NSStringFormatValueTypeKey": specifier,
        }
        if "variations" in sub:
            for cat, payload in sub["variations"]["plural"].items():
                variable[cat] = expand_arg_token(payload["stringUnit"]["value"], specifier)
        else:
            variable["other"] = expand_arg_token(
                sub.get("stringUnit", {}).get("value", substitution_placeholder(specifier)),
                specifier,
            )
        entry[name] = variable
    return entry


def localization_kind(loc_payload: dict) -> str:
    if "substitutions" in loc_payload:
        return "substitutions"
    if "variations" in loc_payload:
        return "plural"
    return "simple"


def write_localizable() -> tuple[int, int]:
    simple_count = 0
    plural_count = 0
    for loc in LOCALES:
        simple: dict[str, str] = {}
        plural: dict[str, dict] = {}
        for key, entry in strings.items():
            payload = entry["localizations"][loc]
            kind = localization_kind(payload)
            if kind == "simple":
                simple[key] = payload["stringUnit"]["value"]
                simple_count += 1
            elif kind == "plural":
                plural[key] = stringsdict_entry_from_plural(payload)
                plural_count += 1
            else:
                plural[key] = stringsdict_entry_from_substitutions(payload)
                plural_count += 1

        folder = RESOURCES / f"{loc}.lproj"
        folder.mkdir(parents=True, exist_ok=True)
        write_strings_file(folder / "Localizable.strings", simple)
        dict_path = folder / "Localizable.stringsdict"
        if plural:
            dict_path.write_bytes(plistlib.dumps(plural, fmt=plistlib.FMT_XML, sort_keys=True))
        elif dict_path.exists():
            dict_path.unlink()
    return simple_count // len(LOCALES), plural_count // len(LOCALES)


INFO_PLIST: dict[str, dict[str, str]] = {
    "CFBundleDisplayName": {"en": "Calc"},
    "CFBundleName": {"en": "Calc"},
    "NSCameraUsageDescription": {
        "en": "Take photos and videos directly into calculator memory",
        "es": "Haz fotos y vídeos directamente en la memoria de la calculadora",
        "fr": "Prendre des photos et des vidéos directement dans la mémoire de la calculatrice",
        "de": "Fotos und Videos direkt im Taschenrechner-Speicher aufnehmen",
        "pt-BR": "Tirar fotos e vídeos diretamente na memória da calculadora",
        "nl": "Maak foto’s en video’s rechtstreeks in het rekenmachinegeheugen",
        "ar": "التقاط صور وفيديوهات مباشرة في ذاكرة الآلة الحاسبة",
    },
    "NSFaceIDUsageDescription": {
        "en": "Unlock your calculator memory",
        "es": "Desbloquear la memoria de la calculadora",
        "fr": "Déverrouiller la mémoire de la calculatrice",
        "de": "Taschenrechner-Speicher entsperren",
        "pt-BR": "Desbloquear a memória da calculadora",
        "nl": "Rekenmachinegeheugen ontgrendelen",
        "ar": "فتح ذاكرة الآلة الحاسبة",
    },
    "NSMicrophoneUsageDescription": {
        "en": "Record audio with videos saved to calculator memory",
        "es": "Grabar audio con los vídeos guardados en la memoria de la calculadora",
        "fr": "Enregistrer le son des vidéos enregistrées dans la mémoire de la calculatrice",
        "de": "Ton zu Videos aufnehmen, die im Taschenrechner-Speicher gespeichert werden",
        "pt-BR": "Gravar áudio nos vídeos salvos na memória da calculadora",
        "nl": "Audio opnemen bij video’s in het rekenmachinegeheugen",
        "ar": "تسجيل الصوت مع الفيديوهات المحفوظة في ذاكرة الآلة الحاسبة",
    },
    "NSPhotoLibraryAddUsageDescription": {
        "en": "Save items from calculator memory",
        "es": "Guardar elementos de la memoria de la calculadora",
        "fr": "Enregistrer des éléments depuis la mémoire de la calculatrice",
        "de": "Elemente aus dem Taschenrechner-Speicher sichern",
        "pt-BR": "Salvar itens da memória da calculadora",
        "nl": "Items uit het rekenmachinegeheugen bewaren",
        "ar": "حفظ العناصر من ذاكرة الآلة الحاسبة",
    },
    "NSPhotoLibraryUsageDescription": {
        "en": "Import photos and videos into calculator memory",
        "es": "Importar fotos y vídeos a la memoria de la calculadora",
        "fr": "Importer des photos et des vidéos dans la mémoire de la calculatrice",
        "de": "Fotos und Videos in den Taschenrechner-Speicher importieren",
        "pt-BR": "Importar fotos e vídeos para a memória da calculadora",
        "nl": "Foto’s en video’s importeren in het rekenmachinegeheugen",
        "ar": "استيراد الصور والفيديوهات إلى ذاكرة الآلة الحاسبة",
    },
}


def write_info_plist_strings() -> None:
    for loc in LOCALES:
        pairs = {
            key: translations[loc]
            for key, translations in INFO_PLIST.items()
            if loc in translations
        }
        folder = RESOURCES / f"{loc}.lproj"
        folder.mkdir(parents=True, exist_ok=True)
        write_strings_file(folder / "InfoPlist.strings", pairs)


def remove_legacy_catalogs() -> list[str]:
    removed: list[str] = []
    for path in LEGACY_CATALOGS:
        if path.exists():
            path.unlink()
            removed.append(path.name)
    return removed


def main() -> None:
    build()
    validate()
    RESOURCES.mkdir(parents=True, exist_ok=True)
    simple, plural = write_localizable()
    write_info_plist_strings()
    removed = remove_legacy_catalogs()
    extra = f"; removed {', '.join(removed)}" if removed else ""
    print(f"Wrote {simple} strings and {plural} plurals in {len(LOCALES)} locales{extra}")


if __name__ == "__main__":
    main()
