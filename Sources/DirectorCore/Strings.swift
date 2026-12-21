import Foundation
#if os(Windows)
import CWin32
#endif

/// Every text of the interface. `%@` is replaced by a name.
public struct Strings {
    // Start screen
    public let heading, insert, click, choose, openButton, drag: String
    // Menus
    public let game, open, mute, view, fullScreen, help, howTo, about, hide, quit, exit: String
    // Open dialog
    public let openVerb, openMessage, directorGames, allFiles: String
    // Errors
    public let cannotOpen, notDirector, wrongVersion, noGame, unreadable, missing: String
    // Help
    public let manual: String

    public static let all: [String: Strings] = [
        "en": Strings(
            heading: "Play an old game", insert: "Insert the game's CD or find its folder.", click: "Click Open.", choose: "Choose the game's .EXE file.", openButton: "Open...", drag: "or drag the game onto this window",
            game: "Game", open: "Open…", mute: "Mute", view: "View", fullScreen: "Full Screen", help: "Help", howTo: "How to Use InsertDisc", about: "About %@", hide: "Hide %@", quit: "Quit %@", exit: "Exit",
            openVerb: "Open", openMessage: "Choose the game's .EXE file, or the folder or CD that contains it.", directorGames: "Director games", allFiles: "All files",
            cannotOpen: "“%@” cannot be opened", notDirector: "This file is not a Macromedia Director game.\n\nIf you chose an installer, such as SETUP or INSTALL, try another .EXE file from the game.",
            wrongVersion: "This game was made with Director %@. For now, InsertDisc only opens Director 4 and 5 games.", noGame: "There is no supported game in this folder.\n\nIf the game has an .EXE file in another folder, choose that file.", unreadable: "The file cannot be read. If it is on a CD, check that the disc is inserted and clean.", missing: "The game needs the file “%@” and it is not there.\n\nOpen the game from its CD, or copy its whole folder, not just the .EXE file.",
            manual: """
                1. Insert the game's CD or find its folder.
                2. Click Open.
                3. Choose the game's .EXE file. It usually has the game's name. Do not choose SETUP or INSTALL.

                You can also drag the file onto the window.
                If there is no .EXE file, choose the first .DIR or .DXR file.

                InsertDisc opens games made with Macromedia Director 4 and 5. Some may not work properly yet.
                """),
        "es": Strings(
            heading: "Juega a un juego antiguo", insert: "Mete el CD del juego o busca su carpeta.", click: "Pulsa Abrir.", choose: "Elige el archivo .EXE del juego.", openButton: "Abrir...", drag: "o arrastra el juego a esta ventana",
            game: "Juego", open: "Abrir…", mute: "Silenciar", view: "Visualización", fullScreen: "Pantalla completa", help: "Ayuda", howTo: "Cómo se usa InsertDisc", about: "Acerca de %@", hide: "Ocultar %@", quit: "Salir de %@", exit: "Salir",
            openVerb: "Abrir", openMessage: "Elige el archivo .EXE del juego, o la carpeta o el CD que lo contiene.", directorGames: "Juegos de Director", allFiles: "Todos los archivos",
            cannotOpen: "No se puede abrir «%@»", notDirector: "Este archivo no es un juego de Macromedia Director.\n\nSi has elegido un instalador, como SETUP o INSTALL, prueba con otro archivo .EXE del juego.",
            wrongVersion: "Este juego se hizo con Director %@. De momento, InsertDisc solo abre los de Director 4 y 5.", noGame: "En esta carpeta no hay ningún juego compatible.\n\nSi el juego tiene un archivo .EXE en otra carpeta, elige ese archivo.", unreadable: "No se puede leer el archivo. Si está en un CD, comprueba que el disco está puesto y limpio.", missing: "El juego necesita el archivo «%@» y no está.\n\nAbre el juego desde su CD o copia la carpeta entera, no solo el archivo .EXE.",
            manual: """
                1. Mete el CD del juego o busca su carpeta.
                2. Pulsa Abrir.
                3. Elige el archivo .EXE del juego. Suele llamarse como el juego. No elijas SETUP ni INSTALL.

                También puedes arrastrar el archivo a la ventana.
                Si no hay ningún .EXE, elige el primer archivo .DIR o .DXR.

                InsertDisc abre juegos hechos con Macromedia Director 4 y 5. Puede que algunos todavía no funcionen bien.
                """),
        "fr": Strings(
            heading: "Jouez à un ancien jeu", insert: "Insérez le CD du jeu ou trouvez son dossier.", click: "Cliquez sur Ouvrir.", choose: "Choisissez le fichier .EXE du jeu.", openButton: "Ouvrir...", drag: "ou faites glisser le jeu ici",
            game: "Jeu", open: "Ouvrir…", mute: "Couper le son", view: "Présentation", fullScreen: "Plein écran", help: "Aide", howTo: "Comment utiliser InsertDisc", about: "À propos de %@", hide: "Masquer %@", quit: "Quitter %@", exit: "Quitter",
            openVerb: "Ouvrir", openMessage: "Choisissez le fichier .EXE du jeu, ou le dossier ou le CD qui le contient.", directorGames: "Jeux Director", allFiles: "Tous les fichiers",
            cannotOpen: "Impossible d’ouvrir « %@ »", notDirector: "Ce fichier n’est pas un jeu Macromedia Director.\n\nSi vous avez choisi un programme d’installation, comme SETUP ou INSTALL, essayez un autre fichier .EXE du jeu.",
            wrongVersion: "Ce jeu a été créé avec Director %@. Pour l’instant, InsertDisc n’ouvre que les jeux Director 4 et 5.", noGame: "Ce dossier ne contient aucun jeu compatible.\n\nSi le jeu a un fichier .EXE dans un autre dossier, choisissez ce fichier.", unreadable: "Impossible de lire le fichier. S’il est sur un CD, vérifiez que le disque est inséré et propre.", missing: "Le jeu a besoin du fichier « %@ », qui est introuvable.\n\nOuvrez le jeu depuis son CD ou copiez tout son dossier, pas seulement le fichier .EXE.",
            manual: """
                1. Insérez le CD du jeu ou trouvez son dossier.
                2. Cliquez sur Ouvrir.
                3. Choisissez le fichier .EXE du jeu. Il porte souvent le nom du jeu. Ne choisissez ni SETUP ni INSTALL.

                Vous pouvez aussi faire glisser le fichier sur la fenêtre.
                S’il n’y a pas de fichier .EXE, choisissez le premier fichier .DIR ou .DXR.

                InsertDisc ouvre les jeux créés avec Macromedia Director 4 et 5. Certains peuvent ne pas encore fonctionner correctement.
                """),
        "de": Strings(
            heading: "Ein altes Spiel spielen", insert: "Spiel-CD einlegen oder den Ordner suchen.", click: "Auf Öffnen klicken.", choose: "Die .EXE-Datei des Spiels auswählen.", openButton: "Öffnen...", drag: "oder das Spiel in dieses Fenster ziehen",
            game: "Spiel", open: "Öffnen …", mute: "Ton aus", view: "Darstellung", fullScreen: "Vollbild", help: "Hilfe", howTo: "So funktioniert InsertDisc", about: "Über %@", hide: "%@ ausblenden", quit: "%@ beenden", exit: "Beenden",
            openVerb: "Öffnen", openMessage: "Wähle die .EXE-Datei des Spiels oder den Ordner oder die CD, auf der sie liegt.", directorGames: "Director-Spiele", allFiles: "Alle Dateien",
            cannotOpen: "„%@“ kann nicht geöffnet werden", notDirector: "Diese Datei ist kein Macromedia-Director-Spiel.\n\nFalls du ein Installationsprogramm wie SETUP oder INSTALL gewählt hast, versuche eine andere .EXE-Datei des Spiels.",
            wrongVersion: "Dieses Spiel wurde mit Director %@ erstellt. InsertDisc öffnet vorerst nur Spiele für Director 4 und 5.", noGame: "In diesem Ordner gibt es kein unterstütztes Spiel.\n\nFalls die .EXE-Datei des Spiels in einem anderen Ordner liegt, wähle diese Datei aus.", unreadable: "Die Datei kann nicht gelesen werden. Falls sie auf einer CD liegt, prüfe, ob die CD eingelegt und sauber ist.", missing: "Das Spiel braucht die Datei „%@“, sie fehlt aber.\n\nÖffne das Spiel von seiner CD oder kopiere den ganzen Ordner, nicht nur die .EXE-Datei.",
            manual: """
                1. Lege die Spiel-CD ein oder suche den Ordner des Spiels.
                2. Klicke auf Öffnen.
                3. Wähle die .EXE-Datei des Spiels. Sie heißt meist wie das Spiel. Wähle nicht SETUP oder INSTALL.

                Du kannst die Datei auch in das Fenster ziehen.
                Gibt es keine .EXE-Datei, wähle die erste .DIR- oder .DXR-Datei.

                InsertDisc öffnet Spiele, die mit Macromedia Director 4 und 5 erstellt wurden. Manche funktionieren vielleicht noch nicht richtig.
                """),
        "it": Strings(
            heading: "Gioca a un vecchio gioco", insert: "Inserisci il CD del gioco o trova la sua cartella.", click: "Fai clic su Apri.", choose: "Scegli il file .EXE del gioco.", openButton: "Apri...", drag: "o trascina il gioco in questa finestra",
            game: "Gioco", open: "Apri…", mute: "Disattiva audio", view: "Vista", fullScreen: "Schermo intero", help: "Aiuto", howTo: "Come usare InsertDisc", about: "Informazioni su %@", hide: "Nascondi %@", quit: "Esci da %@", exit: "Esci",
            openVerb: "Apri", openMessage: "Scegli il file .EXE del gioco, oppure la cartella o il CD che lo contiene.", directorGames: "Giochi Director", allFiles: "Tutti i file",
            cannotOpen: "Impossibile aprire “%@”", notDirector: "Questo file non è un gioco Macromedia Director.\n\nSe hai scelto un programma di installazione, come SETUP o INSTALL, prova un altro file .EXE del gioco.",
            wrongVersion: "Questo gioco è stato creato con Director %@. Per ora InsertDisc apre solo i giochi Director 4 e 5.", noGame: "In questa cartella non c’è nessun gioco compatibile.\n\nSe il gioco ha un file .EXE in un’altra cartella, scegli quel file.", unreadable: "Impossibile leggere il file. Se è su un CD, controlla che il disco sia inserito e pulito.", missing: "Il gioco ha bisogno del file “%@”, che non c’è.\n\nApri il gioco dal suo CD o copia tutta la cartella, non solo il file .EXE.",
            manual: """
                1. Inserisci il CD del gioco o trova la sua cartella.
                2. Fai clic su Apri.
                3. Scegli il file .EXE del gioco. Di solito ha il nome del gioco. Non scegliere SETUP o INSTALL.

                Puoi anche trascinare il file nella finestra.
                Se non c’è un file .EXE, scegli il primo file .DIR o .DXR.

                InsertDisc apre i giochi creati con Macromedia Director 4 e 5. Alcuni potrebbero non funzionare ancora bene.
                """),
        "pt": Strings(
            heading: "Jogue um jogo antigo", insert: "Insira o CD do jogo ou encontre a sua pasta.", click: "Clique em Abrir.", choose: "Escolha o .EXE do jogo.", openButton: "Abrir...", drag: "ou arraste o jogo para esta janela",
            game: "Jogo", open: "Abrir…", mute: "Sem som", view: "Visualização", fullScreen: "Tela cheia", help: "Ajuda", howTo: "Como usar o InsertDisc", about: "Sobre o %@", hide: "Ocultar %@", quit: "Sair do %@", exit: "Sair",
            openVerb: "Abrir", openMessage: "Escolha o .EXE do jogo, ou a pasta ou o CD que o contém.", directorGames: "Jogos do Director", allFiles: "Todos",
            cannotOpen: "Não é possível abrir “%@”", notDirector: "Isto não é um jogo do Macromedia Director.\n\nSe escolheu um instalador, como SETUP ou INSTALL, tente outro .EXE do jogo.",
            wrongVersion: "Este jogo foi feito com o Director %@. Por enquanto, o InsertDisc só abre jogos do Director 4 e 5.", noGame: "Não há nenhum jogo compatível nesta pasta.\n\nSe o jogo tiver um .EXE em outra pasta, escolha-o.", unreadable: "Não é possível ler o jogo. Se estiver num CD, verifique se o disco está inserido e limpo.", missing: "O jogo precisa de “%@”, que não foi encontrado.\n\nAbra o jogo a partir do CD ou copie a pasta inteira, não só o .EXE.",
            manual: """
                1. Insira o CD do jogo ou encontre a sua pasta.
                2. Clique em Abrir.
                3. Escolha o .EXE do jogo. Costuma ter o nome do jogo. Não escolha SETUP nem INSTALL.

                Também pode arrastar o .EXE para a janela.
                Se não houver nenhum .EXE, escolha o primeiro .DIR ou .DXR.

                O InsertDisc abre jogos feitos com o Macromedia Director 4 e 5. Alguns podem ainda não funcionar bem.
                """),
        "ca": Strings(
            heading: "Juga a un joc antic", insert: "Posa el CD del joc o busca'n la carpeta.", click: "Prem Obre.", choose: "Tria el fitxer .EXE del joc.", openButton: "Obre...", drag: "o arrossega el joc a aquesta finestra",
            game: "Joc", open: "Obre…", mute: "Silencia", view: "Visualització", fullScreen: "Pantalla completa", help: "Ajuda", howTo: "Com es fa servir InsertDisc", about: "Quant a %@", hide: "Amaga %@", quit: "Surt de %@", exit: "Surt",
            openVerb: "Obre", openMessage: "Tria el fitxer .EXE del joc, o la carpeta o el CD que el conté.", directorGames: "Jocs de Director", allFiles: "Tots els fitxers",
            cannotOpen: "No es pot obrir «%@»", notDirector: "Aquest fitxer no és un joc de Macromedia Director.\n\nSi has triat un instal·lador, com ara SETUP o INSTALL, prova un altre fitxer .EXE del joc.",
            wrongVersion: "Aquest joc es va fer amb Director %@. De moment, InsertDisc només obre els de Director 4 i 5.", noGame: "En aquesta carpeta no hi ha cap joc compatible.\n\nSi el joc té un fitxer .EXE en una altra carpeta, tria aquell fitxer.", unreadable: "No es pot llegir el fitxer. Si és en un CD, comprova que el disc estigui posat i net.", missing: "El joc necessita el fitxer «%@» i no hi és.\n\nObre el joc des del seu CD o copia'n la carpeta sencera, no només el fitxer .EXE.",
            manual: """
                1. Posa el CD del joc o busca'n la carpeta.
                2. Prem Obre.
                3. Tria el fitxer .EXE del joc. Sol tenir el nom del joc. No triïs SETUP ni INSTALL.

                També pots arrossegar el fitxer a la finestra.
                Si no hi ha cap .EXE, tria el primer fitxer .DIR o .DXR.

                InsertDisc obre jocs fets amb Macromedia Director 4 i 5. Pot ser que alguns encara no funcionin bé.
                """),
    ]

    /// Language code in use: the first one in the system's list that has a translation, or English.
    /// INSERTDISC_LANG overrides it, for testing.
    public static let language: String = {
        var wanted = Locale.preferredLanguages
        #if os(Windows)
        var b = [CChar](repeating: 0, count: 512)
        if rp_languages(&b, 512) != 0 { wanted = String(cString: b).split(separator: ",").map(String.init) }
        #endif
        if let l = ProcessInfo.processInfo.environment["INSERTDISC_LANG"] { wanted = [l] }
        return wanted.map { String($0.prefix { $0 != "-" && $0 != "_" }).lowercased() }.first { all[$0] != nil } ?? "en"
    }()
    public static let current = all[language]!
}
extension String {
    /// Fills in the `%@`.
    public func with(_ name: String) -> String { replacingOccurrences(of: "%@", with: name) }
}

public func explain(_ e: Error) -> String {
    let t = Strings.current
    switch e as? Game.Failure {
    case .notDirector?: return t.notDirector
    case .version(let v)?: return t.wrongVersion.with(Game.version(v))
    case .noGameInFolder?: return t.noGame
    default: return t.unreadable
    }
}
