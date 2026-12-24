import Foundation
import XCTest

/// Suite de vérification visuelle IW-UI-01 : atteint chaque écran principal
/// sans intervention manuelle et sauvegarde des captures PNG sur l'hôte
/// (dossier $TMPDIR/iw-ui01-shots/, à récupérer après chaque exécution).
/// Chaque lancement passe --demo-screen <écran> + --demo-sessions seed :
/// écrans déterministes, synchro ignorée, jeu de 5 séances de test semé
/// dans le magasin (jamais en production — argument absent au lancement normal).
final class ScreensUITests: XCTestCase {

    var app: XCUIApplication!

    override func setUp() {
        super.setUp()
        continueAfterFailure = false
        app = XCUIApplication()
    }

    // MARK: - Helpers

    /// Sauvegarde la capture courante dans le dossier commun des captures.
    private func save_screenshot(named name: String) {
        let base = ProcessInfo.processInfo.environment["TMPDIR"] ?? "/tmp/"
        let shotsDir = URL(fileURLWithPath: base).appendingPathComponent("iw-ui01-shots", isDirectory: true)
        try? FileManager.default.createDirectory(at: shotsDir, withIntermediateDirectories: true)
        let url = shotsDir.appendingPathComponent(name + ".png")
        var saved = false
        do {
            try app.screenshot().pngRepresentation.write(to: url)
            saved = true
        } catch {
            saved = false
        }
        print("IW_SHOT \(saved ? "OK" : "ECHEC") \(url.path)")
    }

    /// Attend l'existence d'un élément par polling (jamais d'échec au timeout).
    private func wait_for(_ element: XCUIElement, timeout: TimeInterval = 8) {
        let deadline = Date().addingTimeInterval(timeout)
        while !element.exists {
            if Date() >= deadline {
                break
            }
            Thread.sleep(forTimeInterval: 0.2)
        }
    }

    /// Répond aux éventuels alertes système (ex. autorisation Santé) pour
    /// garder des captures déterministes ; sans effet si aucune alerte.
    private func handle_system_prompts() {
        let deadline = Date().addingTimeInterval(3)
        while Date() < deadline {
            let alert = app.alerts.firstMatch
            if alert.exists {
                let authorize = alert.buttons["Autoriser"]
                if authorize.exists {
                    authorize.tap()
                } else {
                    let lastButton = alert.buttons.allElementsBoundByIndex.last
                    if let lastButton {
                        lastButton.tap()
                    }
                }
                Thread.sleep(forTimeInterval: 0.5)
                continue
            }
            Thread.sleep(forTimeInterval: 0.5)
        }
    }

    /// Apparence demandée pour les captures (« dark » ou « light »), lue dans
    /// un fichier d'hôte (/tmp/iw-ui01-appearance) : xcodebuild ne transmet
    /// pas les variables d'environnement au runner de tests, et le réglage
    /// système du simulateur headless n'est pas pilotable.
    private func requested_appearance() -> String? {
        let path = URL(fileURLWithPath: "/tmp/iw-ui01-appearance")
        if let content = try? String(contentsOf: path, encoding: .utf8) {
            let trimmed = content.trimmingCharacters(in: .whitespacesAndNewlines)
            if trimmed == "dark" {
                return "dark"
            } else if trimmed == "light" {
                return "light"
            }
        }
        return nil
    }

    /// Lancement déterministe : écran demandé + semis des séances de test
    /// + apparence forcée si demandée + textes agrandis si demandés.
    private func launch_demo(_ screen: String, largeText: Bool = false) {
        var arguments = ["--demo-screen", screen, "--demo-sessions", "seed"]
        let appearance = requested_appearance()
        if appearance == "dark" {
            arguments += ["--demo-appearance", "dark"]
        } else if appearance == "light" {
            arguments += ["--demo-appearance", "light"]
        }
        if largeText {
            arguments.append("--demo-large-text")
        }
        app.launchArguments = arguments
        app.launch()
        handle_system_prompts()
    }

    /// Onglet activités : libellé « Activités » (refonte) ou « Historique » (avant).
    private func tap_activities_tab() {
        let activities = app.tabBars.buttons["Activités"]
        let history = app.tabBars.buttons["Historique"]
        if activities.exists {
            activities.tap()
        } else if history.exists {
            history.tap()
        }
    }

    /// Deuxième séance de l'historique (séance partielle dans les données de test) :
    /// boutons de cartes identifiés « activity-card » après refonte, cellules
    /// de liste avant refonte.
    private func tap_second_activity() {
        let cards = app.buttons.matching(identifier: "activity-card")
        let tableCells = app.tables.cells
        if cards.count >= 2 {
            cards.element(boundBy: 1).tap()
        } else if tableCells.count >= 2 {
            tableCells.element(boundBy: 1).tap()
        }
    }

    /// Défile l'écran courant vers le haut.
    private func scroll_up() {
        app.swipeUp()
        Thread.sleep(forTimeInterval: 1.5)
    }

    // MARK: - Captures

    /// Écran d'accueil (onglet actif par défaut).
    func test_01_home() {
        launch_demo("home")
        wait_for(app.tabBars.firstMatch)
        Thread.sleep(forTimeInterval: 2.5)
        save_screenshot(named: "home")
    }

    /// Historique / activités.
    func test_02_history() {
        launch_demo("activities")
        tap_activities_tab()
        wait_for(app.scrollViews.firstMatch)
        Thread.sleep(forTimeInterval: 2.0)
        save_screenshot(named: "history")
    }

    /// Détail de la séance complète (plus récente) : haut, graphiques, bas.
    func test_03_detail_full() {
        launch_demo("detail")
        Thread.sleep(forTimeInterval: 4.0)
        save_screenshot(named: "detail_top")
        scroll_up()
        save_screenshot(named: "detail_mid")
        scroll_up()
        save_screenshot(named: "detail_bottom")
    }

    /// Détail de la séance partielle (états indisponibles).
    func test_04_detail_partial() {
        launch_demo("activities")
        tap_activities_tab()
        Thread.sleep(forTimeInterval: 1.0)
        tap_second_activity()
        Thread.sleep(forTimeInterval: 3.0)
        save_screenshot(named: "detail_partial")
    }

    /// Statistiques (période par défaut, puis « Tout » si le sélecteur existe).
    func test_05_stats() {
        launch_demo("stats")
        Thread.sleep(forTimeInterval: 3.0)
        save_screenshot(named: "stats")
        let allPeriod = app.segmentedControls.buttons["Tout"]
        if allPeriod.exists {
            allPeriod.tap()
            Thread.sleep(forTimeInterval: 1.5)
            save_screenshot(named: "stats_all")
        }
    }

    /// Réglages.
    func test_06_settings() {
        launch_demo("settings")
        let settingsTab = app.tabBars.buttons["Réglages"]
        if settingsTab.exists {
            settingsTab.tap()
        }
        Thread.sleep(forTimeInterval: 1.5)
        save_screenshot(named: "settings")
    }

    /// Suivi live : bandeau sur l'accueil puis écran live (après refonte ;
    /// avant refonte l'argument est ignoré et l'écran d'attente est capturé).
    /// Le bandeau est un bouton identifié « live-banner » (identifiant posé
    /// sur le NavigationLink pour rester stable dans l'arbre XCUITest).
    func test_07_live() {
        launch_demo("live")
        Thread.sleep(forTimeInterval: 3.0)
        save_screenshot(named: "home_live")
        let banner = app.buttons.matching(identifier: "live-banner")
        if banner.count >= 1 {
            banner.element(boundBy: 0).tap()
            Thread.sleep(forTimeInterval: 2.5)
            save_screenshot(named: "live_screen")
        }
    }

    // MARK: - Captures IW-UI-01-C01

    /// Détail de séance : filtres horizontaux (IW-UI-01-C04 §13) — un appui
    /// masque les cartes non concernées, le résumé reste permanent.
    func test_08_detail_sections() {
        launch_demo("detail")
        Thread.sleep(forTimeInterval: 4.0)
        tap_filter_chip("Performance")
        save_screenshot(named: "detail_section_performance")
        tap_filter_chip("Cardio")
        save_screenshot(named: "detail_section_cardio")
        tap_filter_chip("Parcours")
        save_screenshot(named: "detail_section_parcours")
        tap_filter_chip("Météo")
        save_screenshot(named: "detail_section_meteo")
        tap_filter_chip("Sommeil")
        save_screenshot(named: "detail_section_sommeil")
    }

    /// Détail d'une activité importée de l'app Santé : la fixture de
    /// vérification apparaît en 3e carte de la liste (plus ancienne que la
    /// séance partielle, plus récente que la séance de -6 j).
    func test_09_health_detail() {
        launch_demo("activities")
        tap_activities_tab()
        Thread.sleep(forTimeInterval: 1.0)
        let cards = app.buttons.matching(identifier: "activity-card")
        wait_for(cards.element(boundBy: 2))
        cards.element(boundBy: 2).tap()
        Thread.sleep(forTimeInterval: 3.0)
        save_screenshot(named: "health_detail_top")
        scroll_up()
        save_screenshot(named: "health_detail_stats")
        scroll_up()
        save_screenshot(named: "health_detail_bottom")
    }

    /// Comparaison de deux séances (bouton « Comparer » de la barre d'outils
    /// de l'écran activités).
    func test_10_comparison() {
        launch_demo("activities")
        tap_activities_tab()
        Thread.sleep(forTimeInterval: 1.0)
        let compare = app.navigationBars.buttons["Comparer"]
        if compare.exists {
            compare.tap()
        } else {
            app.buttons["Comparer"].tap()
        }
        Thread.sleep(forTimeInterval: 2.5)
        save_screenshot(named: "comparison")
    }

    /// Bas de l'écran statistiques : records, charge/régularité et indicateurs
    /// physiologiques (VO2max en dernier, jamais une grande carte en tête).
    func test_11_stats_bottom() {
        launch_demo("stats")
        Thread.sleep(forTimeInterval: 3.0)
        let physiology = app.staticTexts["Indicateurs physiologiques"]
        var attempts = 0
        while !physiology.isHittable && attempts < 15 {
            scroll_up()
            attempts += 1
        }
        Thread.sleep(forTimeInterval: 1.0)
        save_screenshot(named: "stats_bottom")
    }

    /// Unités impériales : bascule dans Réglages, vérification sur l'accueil et
    /// les activités (miles, min/mi, mph), puis retour au métrique pour garder
    /// les captures suivantes déterministes.
    func test_12_imperial() {
        launch_demo("settings")
        let settingsTab = app.tabBars.buttons["Réglages"]
        if settingsTab.exists {
            settingsTab.tap()
        }
        Thread.sleep(forTimeInterval: 1.5)
        let imperial = app.segmentedControls.buttons["Impérial"]
        if imperial.exists {
            imperial.tap()
            Thread.sleep(forTimeInterval: 1.0)
        }
        let homeTab = app.tabBars.buttons["Accueil"]
        if homeTab.exists {
            homeTab.tap()
        }
        Thread.sleep(forTimeInterval: 1.5)
        save_screenshot(named: "home_imperial")
        tap_activities_tab()
        Thread.sleep(forTimeInterval: 1.5)
        save_screenshot(named: "activities_imperial")
        // Retour métrique : les tests suivants capturent l'unité par défaut.
        if settingsTab.exists {
            settingsTab.tap()
            Thread.sleep(forTimeInterval: 1.0)
        }
        let metric = app.segmentedControls.buttons["Métrique"]
        if metric.exists {
            metric.tap()
            Thread.sleep(forTimeInterval: 0.5)
        }
    }

    /// Textes agrandis (XXXL via --demo-large-text) : vérifie l'absence de
    /// troncature ou de chevauchement sur l'accueil et les activités. La
    /// typographie de l'app est à tailles fixes (charte) ; seuls les éléments
    /// dynamiques (titres, onglets, contrôles) suivent la taille demandée.
    func test_13_large_text() {
        launch_demo("home", largeText: true)
        wait_for(app.tabBars.firstMatch)
        Thread.sleep(forTimeInterval: 2.5)
        save_screenshot(named: "home_largetext")
        tap_activities_tab()
        Thread.sleep(forTimeInterval: 1.5)
        save_screenshot(named: "activities_largetext")
    }

    // MARK: - Captures IW-UI-01-C02

    /// IW-UI-01-C02 : capture de CHAQUE carte du détail de séance (15 cartes,
    /// ordre imposé). Séance de référence ~13 km (la plus récente du semis,
    /// ouverte par --demo-screen detail). Chaque carte porte un identifiant
    /// de capture posé dans la vue ; le défilement avance dans le sens du
    /// document, avec retour en haut en cas de dépassement.
    func test_14_detail_cards_c02() {
        launch_demo("detail")
        Thread.sleep(forTimeInterval: 4.0)
        capture_card(identifier: "card-summary", named: "c02_card_01_summary")
        capture_card(identifier: "card-parcours", named: "c02_card_02_parcours")
        // Fix P0 tracé carte : cycle de coloration Parcours → Allure → FC → Parcours.
        tap_track_mode("Allure")
        save_screenshot(named: "c02_card_02b_parcours_allure")
        tap_track_mode("FC")
        save_screenshot(named: "c02_card_02c_parcours_fc")
        tap_track_mode("Parcours")
        save_screenshot(named: "c02_card_02d_parcours_uni")
        capture_card(identifier: "card-allure", named: "c02_card_03_allure")
        capture_card(identifier: "card-fc", named: "c02_card_04_fc")
        capture_card(identifier: "card-zones", named: "c02_card_05_zones")
        capture_card(identifier: "card-performance", named: "c02_card_06_performance")
        capture_card(identifier: "card-cadence", named: "c02_card_07_cadence")
        capture_card(identifier: "card-puissance", named: "c02_card_08_puissance")
        capture_card(identifier: "card-biomecanique", named: "c02_card_09_biomecanique")
        capture_card(identifier: "card-altimetrie", named: "c02_card_10_altimetrie")
        capture_card(identifier: "card-vo2max", named: "c02_card_11_vo2max")
        capture_card(identifier: "card-meteo", named: "c02_card_12_meteo")
        capture_card(identifier: "card-sommeil-precedent", named: "c02_card_13_sommeil_precedent")
        capture_card(identifier: "card-sommeil-suivant", named: "c02_card_14_sommeil_suivant")
        capture_card(identifier: "card-qualite", named: "c02_card_15_qualite")
    }

    // MARK: - Stabilité IW-STABILITY-01

    /// IW-STABILITY-01 : reproduction exacte du crash P0 (débordement de pile
    /// du thread principal au push du détail, SIGSEGV sur la Stack Guard).
    /// Ouvre 10 fois de suite le même détail avec retour à la liste ; avant
    /// correction, le premier push fait planter l'application.
    func test_15_detail_open_stability() {
        launch_demo("activities")
        tap_activities_tab()
        Thread.sleep(forTimeInterval: 1.0)
        let cards = app.buttons.matching(identifier: "activity-card")
        wait_for(cards.element(boundBy: 0))
        for _ in 0 ..< 10 {
            cards.element(boundBy: 0).tap()
            let summary = app.descendants(matching: .any).matching(identifier: "card-summary").firstMatch
            let opened = summary.waitForExistence(timeout: 10)
            XCTAssertTrue(opened, "Détail de séance inaccessible après ouverture (crash ?)")
            if !opened {
                break
            }
            // Retour à la liste avant l'ouverture suivante.
            let back = app.navigationBars.buttons.firstMatch
            if back.exists {
                back.tap()
            }
            Thread.sleep(forTimeInterval: 1.0)
        }
    }

    /// IW-STABILITY-01 : parcours des séances réelles (mode réel, sans
    /// argument de vérification) : ouvre jusqu'à 20 séances différentes de
    /// l'historique (importées Santé, anciennes ou incomplètes comprises) et
    /// vérifie que l'application survit à chaque ouverture.
    func test_16_real_sessions_open() {
        app.launchArguments = []
        app.launch()
        handle_system_prompts()
        tap_activities_tab()
        Thread.sleep(forTimeInterval: 2.0)
        let cards = app.buttons.matching(identifier: "activity-card")
        wait_for(cards.element(boundBy: 0))
        let count = min(20, cards.count)
        print("IW_REAL_SESSIONS \(count)")
        let tab_bar_top = app.tabBars.buttons.firstMatch.frame.minY
        for index in 0 ..< count {
            let card = cards.element(boundBy: index)
            // La carte doit être entièrement dégagée de la tab bar avant le
            // tap : une carte partiellement visible dont le centre est sous
            // la tab bar bascule d'onglet au lieu d'ouvrir le détail
            // (observé sur la 5e carte réelle ; l'IHM n'est pas fautive).
            var attempts = 0
            while card.frame.maxY > tab_bar_top - 10 && attempts < 12 {
                app.swipeUp()
                Thread.sleep(forTimeInterval: 1.0)
                attempts += 1
            }
            card.tap()
            // Signal d'ouverture commun aux deux vues de détail (course et
            // entraînement Santé) : le bouton retour de navigation, présent
            // dès que le push est complet. Fenêtre de 30 s : juste après un
            // redémarrage, le premier détail lourd peut mettre plus de temps
            // à se rendre en mode Debug (fichiers de ~1 Mo, analyses non
            // optimisées) — observé sans crash sur la séance n°6 post-reboot.
            let back = app.navigationBars.buttons.firstMatch
            let opened = back.waitForExistence(timeout: 30)
            XCTAssertTrue(opened, "Séance réelle n°\(index + 1) inaccessible après ouverture (crash ?)")
            if !opened {
                break
            }
            if back.exists {
                back.tap()
            }
            Thread.sleep(forTimeInterval: 1.0)
        }
    }

    // MARK: - Captures IW-UI-01-C04

    /// IW-UI-01-C04 §13 : comportement des filtres — « Cardio » masque les
    /// cartes non cardio (le parcours disparaît), un second appui sur le même
    /// filtre revient à « Tous » (le parcours réapparaît).
    func test_17_filters_c04() {
        launch_demo("detail")
        Thread.sleep(forTimeInterval: 4.0)
        let routeCard = app.descendants(matching: .any).matching(identifier: "card-parcours").firstMatch
        let fcCard = app.descendants(matching: .any).matching(identifier: "card-fc").firstMatch
        XCTAssertTrue(routeCard.exists, "Carte parcours absente en mode « Tous »")
        tap_filter_chip("Cardio")
        Thread.sleep(forTimeInterval: 1.5)
        save_screenshot(named: "c04_filter_cardio")
        XCTAssertFalse(routeCard.exists, "Filtre Cardio : la carte parcours doit être masquée")
        XCTAssertTrue(fcCard.exists, "Filtre Cardio : la carte FC doit rester visible")
        // Second appui sur le filtre actif : retour à « Tous ».
        tap_filter_chip("Cardio")
        Thread.sleep(forTimeInterval: 1.5)
        save_screenshot(named: "c04_filter_tous")
        XCTAssertTrue(routeCard.exists, "Retour « Tous » : la carte parcours doit réapparaître")
        // Capsule HORS ÉCRAN (à droite de la barre) : Météo.
        let weatherCard = app.descendants(matching: .any).matching(identifier: "card-meteo").firstMatch
        tap_filter_chip("Météo")
        Thread.sleep(forTimeInterval: 1.5)
        save_screenshot(named: "c04_filter_meteo")
        XCTAssertTrue(weatherCard.exists, "Filtre Météo : la carte météo doit être visible")
        XCTAssertFalse(routeCard.exists, "Filtre Météo : la carte parcours doit être masquée")
        // Retour à « Tous » : la capsule est maintenant à GAUCHE de la barre.
        tap_filter_chip("Tous")
        Thread.sleep(forTimeInterval: 1.5)
        XCTAssertTrue(routeCard.exists, "Retour « Tous » depuis Météo : la carte parcours doit réapparaître")
    }

    /// IW-UI-01-C04 §3/§4 : axe global [Distance | Temps] posé sur la carte
    /// allure/vitesse — la bascule change l'abscisse de tous les graphiques.
    func test_18_axis_c04() {
        launch_demo("detail")
        Thread.sleep(forTimeInterval: 4.0)
        let timeButton = app.segmentedControls.buttons["Temps"]
        var attempts = 0
        while !timeButton.isHittable && attempts < 24 {
            app.swipeUp()
            Thread.sleep(forTimeInterval: 0.8)
            attempts += 1
        }
        if timeButton.isHittable {
            timeButton.tap()
            Thread.sleep(forTimeInterval: 1.5)
            save_screenshot(named: "c04_axis_temps")
        }
        let distanceButton = app.segmentedControls.buttons["Distance"]
        if distanceButton.isHittable {
            distanceButton.tap()
            Thread.sleep(forTimeInterval: 1.5)
            save_screenshot(named: "c04_axis_distance")
        }
        // Curseur de graphique : appui au centre du tracé FC. La zone de
        // tracé doit être dans l'écran (un appui hors écran serait clampé sur
        // la barre de filtres fixe et changerait de filtre).
        let fcCard = app.descendants(matching: .any).matching(identifier: "card-fc").firstMatch
        reveal_chart_card(fcCard, maxAttempts: 24)
        if chart_card_clear(fcCard) {
            // Glissement lent à travers le tracé : un simple appui ne génère
            // aucun événement de sélection ; la sélection persiste ensuite
            // (IWMetricChart conserve le dernier point) — règle verticale +
            // valeur au point + lecture sous le graphique.
            let dragStart = fcCard.coordinate(withNormalizedOffset: .init(dx: 0.75, dy: 0.5))
            let dragEnd = fcCard.coordinate(withNormalizedOffset: .init(dx: 0.25, dy: 0.5))
            dragStart.press(forDuration: 0.3, thenDragTo: dragEnd)
            Thread.sleep(forTimeInterval: 1.2)
            save_screenshot(named: "c04_cursor_fc")
        }
    }

    /// IW-UI-01-C04 §2 : la miniature STATIQUE ouvre la carte interactive plein
    /// écran (fullScreenCover) ; recentrage et fermeture vérifiés, le mode de
    /// coloration est conservé entre miniature et plein écran.
    func test_19_fullscreen_map_c04() {
        launch_demo("detail")
        Thread.sleep(forTimeInterval: 4.0)
        let mini = app.descendants(matching: .any).matching(identifier: "route-mini").firstMatch
        for _ in 0..<20 where !mini.isHittable { app.swipeUp() }
        XCTAssertTrue(mini.waitForExistence(timeout: 10))
        if mini.isHittable {
            mini.tap()
            let fullscreen = app.descendants(matching: .any).matching(identifier: "route-fullscreen").firstMatch
            let opened = fullscreen.waitForExistence(timeout: 15)
            XCTAssertTrue(opened, "Carte plein écran inaccessible après appui sur la miniature")
            if opened {
                Thread.sleep(forTimeInterval: 2.0)
                save_screenshot(named: "c04_map_fullscreen")
                // La barre flottante plein écran porte un identifiant par bouton
                // (le contenu du safeAreaInset n'est pas descendant de la carte) ;
                // le trait « sélectionné » marque le mode actif.
                tap_fullscreen_track_mode("Allure")
                XCTAssertTrue(app.buttons.matching(identifier: "route-mode-pace").firstMatch.isSelected)
                // Captures des trois modes de la barre flottante.
                tap_fullscreen_track_mode("Parcours")
                save_screenshot(named: "c04_map_mode_parcours")
                tap_fullscreen_track_mode("Allure")
                save_screenshot(named: "c04_map_mode_allure")
                tap_fullscreen_track_mode("FC")
                save_screenshot(named: "c04_map_mode_fc")
                let recenter = app.buttons.matching(identifier: "route-recenter").firstMatch
                if recenter.exists {
                    recenter.tap()
                    Thread.sleep(forTimeInterval: 1.5)
                    save_screenshot(named: "c04_map_recentered")
                }
                let close = app.buttons.matching(identifier: "route-close").firstMatch
                if close.exists {
                    close.tap()
                    Thread.sleep(forTimeInterval: 1.5)
                    save_screenshot(named: "c04_map_closed")
                }
            }
        }
    }

    /// IW-UI-01-C04 §14 : validation sur DONNÉES RÉELLES de la longue course
    /// de l'appareil (≥ 12 km) : détail complet parcouru par captures
    /// successives, filtres, plein écran parcours avec 10 cycles
    /// Parcours→Allure→FC→Parcours. Sur le simulateur (pas de données
    /// réelles), le test passe sans action.
    func test_20_real_run_c04() {
        #if targetEnvironment(simulator)
        print("IW_REAL_RUN_C04 ignoré (simulateur)")
        return
        #endif
        app.launchArguments = []
        app.launch()
        handle_system_prompts()
        tap_activities_tab()
        Thread.sleep(forTimeInterval: 2.0)
        let cards = app.buttons.matching(identifier: "activity-card")
        wait_for(cards.element(boundBy: 0))
        let count = min(20, cards.count)
        // Première carte dont la distance affichée est ≥ 12 km (course réelle).
        var targetIndex = -1
        for index in 0 ..< count {
            let label = cards.element(boundBy: index).label
            if let distanceKm = parse_card_distance_km(label) {
                if distanceKm >= 12.0 {
                    targetIndex = index
                    break
                }
            }
        }
        if targetIndex < 0 {
            print("IW_REAL_RUN_C04 absent (pas de course ≥ 12 km dans l'historique)")
            return
        }
        let card = cards.element(boundBy: targetIndex)
        // La carte doit être entièrement dégagée de la tab bar avant l'appui.
        let tabBarTop = app.tabBars.buttons.firstMatch.frame.minY
        var attempts = 0
        while card.frame.maxY > tabBarTop - 10 && attempts < 12 {
            app.swipeUp()
            Thread.sleep(forTimeInterval: 1.0)
            attempts += 1
        }
        card.tap()
        let back = app.navigationBars.buttons.firstMatch
        let opened = back.waitForExistence(timeout: 30)
        XCTAssertTrue(opened, "Détail de la longue course réelle inaccessible après ouverture (crash ?)")
        if !opened {
            return
        }
        // Rendu lourd du détail réel (snapshot parcours + graphiques).
        Thread.sleep(forTimeInterval: 4.0)
        save_screenshot(named: "real_run_top")
        // Parcours complet du détail : une capture par section défilée.
        var step = 0
        while step < 8 {
            app.swipeUp()
            Thread.sleep(forTimeInterval: 1.3)
            step += 1
            save_screenshot(named: "real_run_scroll_\(step)")
        }
        // Retour en haut du contenu (la barre de filtres reste fixe).
        var backToTop = 0
        while backToTop < 8 {
            app.swipeDown()
            Thread.sleep(forTimeInterval: 0.7)
            backToTop += 1
        }
        Thread.sleep(forTimeInterval: 1.0)
        // Filtres sur données réelles.
        tap_filter_chip("Performance")
        save_screenshot(named: "real_run_filter_performance")
        tap_filter_chip("Météo")
        save_screenshot(named: "real_run_filter_meteo")
        tap_filter_chip("Tous")
        Thread.sleep(forTimeInterval: 1.0)
        // Curseurs sur données réelles : bascule d'axe globale puis glissement
        // du curseur de graphique sur la courbe FC (checklist §14).
        let timeAxis = app.segmentedControls.buttons["Temps"]
        var axisAttempts = 0
        while !timeAxis.isHittable && axisAttempts < 10 {
            app.swipeUp()
            Thread.sleep(forTimeInterval: 0.8)
            axisAttempts += 1
        }
        if timeAxis.isHittable {
            timeAxis.tap()
            Thread.sleep(forTimeInterval: 1.5)
            save_screenshot(named: "real_run_axis_temps")
            let distanceAxis = app.segmentedControls.buttons["Distance"]
            if distanceAxis.isHittable {
                distanceAxis.tap()
                Thread.sleep(forTimeInterval: 1.0)
            }
        }
        let fcCard = app.descendants(matching: .any).matching(identifier: "card-fc").firstMatch
        reveal_chart_card(fcCard, maxAttempts: 12)
        if chart_card_clear(fcCard) {
            // Glissement lent à travers le tracé (un simple appui ne génère
            // aucun événement de sélection) ; la sélection persiste ensuite.
            let dragStart = fcCard.coordinate(withNormalizedOffset: .init(dx: 0.75, dy: 0.5))
            let dragEnd = fcCard.coordinate(withNormalizedOffset: .init(dx: 0.25, dy: 0.5))
            dragStart.press(forDuration: 0.3, thenDragTo: dragEnd)
            Thread.sleep(forTimeInterval: 1.2)
            save_screenshot(named: "real_run_cursor_fc")
        }
        // Parcours : plein écran, 10 cycles de modes, recentrage, fermeture.
        // La miniature doit être visible avant l'appui (retour en haut éventuellement incomplet).
        let mini = app.descendants(matching: .any).matching(identifier: "route-mini").firstMatch
        var miniAttempts = 0
        while !chip_center_on_screen(mini) && miniAttempts < 10 {
            app.swipeDown()
            Thread.sleep(forTimeInterval: 0.7)
            miniAttempts += 1
        }
        if chip_center_on_screen(mini) {
            mini.tap()
            let fullscreen = app.descendants(matching: .any).matching(identifier: "route-fullscreen").firstMatch
            let mapOpened = fullscreen.waitForExistence(timeout: 15)
            XCTAssertTrue(mapOpened, "Carte plein écran inaccessible sur la course réelle")
            if mapOpened {
                Thread.sleep(forTimeInterval: 2.0)
                save_screenshot(named: "real_run_map_fullscreen")
                // Déplacement natif de la carte, puis recentrage sur le parcours.
                app.swipeUp()
                Thread.sleep(forTimeInterval: 1.5)
                save_screenshot(named: "real_run_map_panned")
                let recenter = app.buttons.matching(identifier: "route-recenter").firstMatch
                if recenter.exists {
                    recenter.tap()
                    Thread.sleep(forTimeInterval: 1.5)
                    save_screenshot(named: "real_run_map_recentered")
                }
                // 10 cycles Parcours→Allure→FC→Parcours (checklist §2) : la
                // carte doit rester vivante et responsive à chaque changement
                // de mode.
                var cycle = 0
                while cycle < 10 {
                    tap_fullscreen_track_mode("Allure")
                    tap_fullscreen_track_mode("FC")
                    tap_fullscreen_track_mode("Parcours")
                    cycle += 1
                    if !fullscreen.exists {
                        break
                    }
                }
                XCTAssertTrue(fullscreen.exists, "Carte plein écran morte au cycle \(cycle)")
                save_screenshot(named: "real_run_map_cycles")
                let close = app.buttons.matching(identifier: "route-close").firstMatch
                if close.exists {
                    close.tap()
                    Thread.sleep(forTimeInterval: 1.5)
                }
            }
        }
        XCTAssertTrue(back.exists, "Application muette en fin de test")
    }

    /// Distance (km) affichée dans le libellé d'une carte d'historique
    /// (ex. « 12,5 km ») ; nil si aucune distance lisible.
    private func parse_card_distance_km(_ label: String) -> Double? {
        let pattern = "(\\d+),(\\d)\\s*km"
        var result: Double?
        if let regex = try? NSRegularExpression(pattern: pattern) {
            let fullRange = NSRange(label.startIndex..., in: label)
            if let match = regex.firstMatch(in: label, range: fullRange) {
                if let wholeRange = Range(match.range(at: 1), in: label),
                   let tenthRange = Range(match.range(at: 2), in: label) {
                    let whole = Double(label[wholeRange]) ?? 0
                    let tenth = Double(label[tenthRange]) ?? 0
                    result = whole + tenth / 10.0
                }
            }
        }
        return result
    }

    // MARK: - Helpers IW-UI-01-C01

    /// Fait défiler jusqu'à rendre la carte demandée visible, puis capture
    /// l'écran. En cas de dépassement (carte très haute), remonte en haut de
    /// page avant de redescendre.
    private func capture_card(identifier: String, named name: String) {
        let card = app.descendants(matching: .any).matching(identifier: identifier).firstMatch
        var attempts = 0
        while !card.isHittable && attempts < 24 {
            app.swipeUp()
            Thread.sleep(forTimeInterval: 1.2)
            attempts += 1
        }
        if !card.isHittable {
            // Dépassement : retour en haut de page puis nouvelle descente.
            var back = 0
            while back < 30 {
                app.swipeDown()
                Thread.sleep(forTimeInterval: 0.5)
                back += 1
            }
            attempts = 0
            while !card.isHittable && attempts < 40 {
                app.swipeUp()
                Thread.sleep(forTimeInterval: 1.2)
                attempts += 1
            }
        }
        Thread.sleep(forTimeInterval: 0.8)
        save_screenshot(named: name)
    }

    /// Touche un mode de coloration du tracé (segmenté de la carte Parcours) ;
    /// attend la stabilisation du rendu avant de laisser capturer.
    private func tap_track_mode(_ label: String) {
        // Scopé au sélecteur de la miniature : une requête globale atteindrait
        // le « Allure » de la carte allure/vitesse.
        let mode = app.segmentedControls.matching(identifier: "route-mini-picker").buttons[label]
        var attempts = 0
        while !mode.isHittable && attempts < 8 {
            Thread.sleep(forTimeInterval: 0.5)
            attempts += 1
        }
        if mode.isHittable {
            mode.tap()
            Thread.sleep(forTimeInterval: 1.5)
        }
    }

    /// Touche un mode de la barre FLOTTANTE de la carte PLEIN ÉCRAN (boutons
    /// identifiés « route-mode-<rawValue> », pour ne pas atteindre le picker
    /// segmenté de la miniature derrière le cover ni les filtres du détail).
    private func tap_fullscreen_track_mode(_ label: String) {
        let identifier = fullscreen_mode_identifier(label)
        let mode = app.buttons.matching(identifier: identifier).firstMatch
        var attempts = 0
        while !mode.isHittable && attempts < 8 {
            Thread.sleep(forTimeInterval: 0.5)
            attempts += 1
        }
        if mode.isHittable {
            mode.tap()
            Thread.sleep(forTimeInterval: 1.2)
        }
    }

    /// Identifiant du bouton de mode de la barre flottante plein écran.
    private func fullscreen_mode_identifier(_ label: String) -> String {
        var result = "route-mode-none"
        if label == "Allure" {
            result = "route-mode-pace"
        } else if label == "FC" {
            result = "route-mode-heartRate"
        }
        return result
    }

    /// Touche une capsule du sélecteur de filtres (IW-UI-01-C04 §13) : la barre
    /// est fixe en haut de l'écran (visible sans défilement) ; on attend la fin
    /// du repositionnement animé avant de laisser capturer.
    private func tap_filter_chip(_ title: String) {
        let chip = app.buttons[title]
        // Laisse stabiliser le rendu après l'ouverture du détail.
        Thread.sleep(forTimeInterval: 0.5)
        // Une capsule défilée hors écran rend isHittable INVALIDE (point
        // d'activation hors écran) : la visibilité est donc testée par le
        // cadre, et la capsule est révélée par balayages successifs sur la
        // barre horizontale avant l'appui.
        var scrolls = 0
        while !chip_center_on_screen(chip) && scrolls < 10 {
            reveal_filter_bar_toward(chip)
            Thread.sleep(forTimeInterval: 0.8)
            scrolls += 1
        }
        if chip_center_on_screen(chip) {
            chip.tap()
        }
        Thread.sleep(forTimeInterval: 1.5)
    }

    /// Vrai si le CENTRE de la capsule est dans la zone visible de l'app
    /// (un centre visible garantit un point d'activation valide).
    private func chip_center_on_screen(_ chip: XCUIElement) -> Bool {
        var result = false
        if chip.exists {
            let center = CGPoint(x: chip.frame.midX, y: chip.frame.midY)
            result = app.frame.contains(center)
        }
        return result
    }

    /// Bas de la barre de filtres fixe (identifiant « filter-bar » posé dans
    /// l'app) ; repli à 170 pt si la barre est introuvable.
    private func filter_bar_bottom() -> CGFloat {
        let bar = app.scrollViews["filter-bar"]
        var result = 170.0
        if bar.exists {
            result = bar.frame.maxY + 12
        }
        return result
    }

    /// Vrai si la carte graphique est entièrement dégagée : sous la barre de
    /// filtres fixe (un appui au centre d'une carte qui la chevauche toucherait
    /// une capsule de filtre) et au-dessus du bord bas de l'écran.
    private func chart_card_clear(_ card: XCUIElement) -> Bool {
        return card.frame.minY >= filter_bar_bottom() && card.frame.maxY <= app.frame.maxY - 40
    }

    /// Défile jusqu'à ce que la carte soit entièrement dégagée ; petits pas
    /// quand elle est coincée sous la barre (un balayage complet la ferait
    /// passer au-dessus de l'écran).
    private func reveal_chart_card(_ card: XCUIElement, maxAttempts: Int) {
        var attempts = 0
        while !chart_card_clear(card) && attempts < maxAttempts {
            if card.frame.minY < filter_bar_bottom() {
                if card.frame.maxY < 0 {
                    // Entièrement passée au-dessus : balayage complet vers le bas.
                    app.swipeDown()
                } else {
                    // Coincée sous la barre fixe : petit décalage vers le bas
                    // (appui puis déplacement d'environ 175 pt).
                    let dragStart = app.coordinate(withNormalizedOffset: .init(dx: 0.5, dy: 0.35))
                    let dragEnd = app.coordinate(withNormalizedOffset: .init(dx: 0.5, dy: 0.55))
                    dragStart.press(forDuration: 0.2, thenDragTo: dragEnd)
                }
            } else {
                app.swipeUp()
            }
            Thread.sleep(forTimeInterval: 0.8)
            attempts += 1
        }
    }

    /// Décale la barre de filtres vers la capsule cible : balayage GAUCHE sur
    /// une capsule visible pour révéler les capsules à droite, balayage DROIT
    /// pour revenir vers « Tous ». Le balayage doit porter sur une CAPSULE :
    /// posé sur le ScrollView de la barre, il est capté par la page verticale
    /// et ne défile pas la barre (vérifié par sonde UI, simulateur et appareil).
    private func reveal_filter_bar_toward(_ chip: XCUIElement) {
        if chip.exists {
            if chip.frame.midX > app.frame.maxX {
                // Capsule à droite : balayage gauche sur une capsule visible.
                if let anchor = visible_filter_chip() {
                    anchor.swipeLeft()
                }
            } else if chip.frame.minX < app.frame.minX {
                // Capsule à gauche (« Tous » après un défilement) : balayage droit.
                if let anchor = visible_filter_chip() {
                    anchor.swipeRight()
                }
            }
        }
    }

    /// Première capsule entièrement visible dans la barre (ancre de balayage).
    private func visible_filter_chip() -> XCUIElement? {
        let labels = ["Tous", "Performance", "Cardio", "Parcours", "Biomécanique", "Altimétrie", "Météo", "Sommeil", "Qualité"]
        var result: XCUIElement? = nil
        for label in labels {
            let chip = app.buttons[label]
            if chip.exists && chip_center_on_screen(chip) {
                result = chip
                break
            }
        }
        return result
    }
    func test_metric_navigation_and_selection() {
        launch_demo("detail")
        let pace = app.buttons["overview-card-allure"]
        for _ in 0..<8 where !pace.isHittable { app.swipeUp() }
        XCTAssertTrue(pace.waitForExistence(timeout: 10))
        pace.tap()
        let plot = app.descendants(matching: .any)["detail-metric-chart"].firstMatch
        XCTAssertTrue(plot.waitForExistence(timeout: 10))
        plot.coordinate(withNormalizedOffset: CGVector(dx: 0.25, dy: 0.5)).tap()
        XCTAssertTrue(app.staticTexts["metric-selection-value"].firstMatch.waitForExistence(timeout: 5))
        app.navigationBars.buttons.firstMatch.tap()
        XCTAssertTrue(pace.waitForExistence(timeout: 10))
    }

    func test_healthfit_detail_screens() {
        launch_demo("detail")
        let screens = [
            ("overview-card-vitesse", "vitesse"),
            ("overview-card-allure", "allure"),
            ("overview-card-splits", "splits"),
            ("overview-card-puissance", "puissance"),
            ("overview-card-biomecanique", "dynamique"),
            ("overview-card-altimetrie", "denivele"),
            ("overview-card-fc", "coeur"),
            ("overview-card-energie", "energie"),
            ("overview-card-charge", "charge")
        ]
        for (identifier, name) in screens {
            let button = app.buttons.matching(identifier: identifier).firstMatch
            for _ in 0..<24 where !button.isHittable {
                if button.exists && button.frame.maxY < 140 {
                    app.swipeDown()
                } else {
                    app.swipeUp()
                }
            }
            XCTAssertTrue(button.isHittable, "Fiche inaccessible : \(name)")
            guard button.isHittable else { continue }
            button.tap()
            let back = app.navigationBars.buttons.firstMatch
            XCTAssertTrue(back.waitForExistence(timeout: 10))
            save_screenshot(named: "detail_\(name)_haut")
            for page in 1...2 {
                app.swipeUp()
                save_screenshot(named: "detail_\(name)_page_\(page)")
            }
            back.tap()
        }
    }

    func test_preview_charts_keep_independent_selections() {
        launch_demo("detail")
        let heart = app.buttons["preview-page-heart"]
        for _ in 0..<8 where !heart.isHittable { app.swipeUp() }
        XCTAssertTrue(heart.waitForExistence(timeout: 10))
        heart.tap()
        let chart = app.descendants(matching: .any)["preview-chart-heart"].firstMatch
        XCTAssertTrue(chart.waitForExistence(timeout: 5))
        chart.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        XCTAssertTrue(app.staticTexts["preview-selection-heart"].waitForExistence(timeout: 5))
        let screenshot = XCTAttachment(screenshot: app.screenshot())
        screenshot.name = "Graphique cardio sélectionné"
        screenshot.lifetime = .keepAlways
        add(screenshot)
        app.buttons["preview-page-power"].tap()
        XCTAssertEqual(app.buttons["preview-page-power"].value as? String, "Sélectionné")
        app.buttons["preview-page-heart"].tap()
        let returned = app.descendants(matching: .any)["preview-chart-heart"].firstMatch
        XCTAssertTrue(returned.waitForExistence(timeout: 5))
        returned.coordinate(withNormalizedOffset: CGVector(dx: 0.6, dy: 0.5)).tap()
        XCTAssertTrue(app.staticTexts["preview-selection-heart"].waitForExistence(timeout: 5))
    }

    func test_preview_chart_swipes_and_scrubs() {
        launch_demo("detail")
        let heart = app.buttons["preview-page-heart"]
        for _ in 0..<8 where !heart.isHittable { app.swipeUp() }
        XCTAssertTrue(heart.waitForExistence(timeout: 10))
        heart.tap()
        let chart = app.descendants(matching: .any)["preview-chart-heart"].firstMatch
        XCTAssertTrue(chart.waitForExistence(timeout: 5))
        let start = chart.coordinate(withNormalizedOffset: CGVector(dx: 0.75, dy: 0.5))
        let end = chart.coordinate(withNormalizedOffset: CGVector(dx: 0.25, dy: 0.5))
        start.press(forDuration: 0.35, thenDragTo: end)
        XCTAssertTrue(app.staticTexts["preview-selection-heart"].waitForExistence(timeout: 5))
        chart.coordinate(withNormalizedOffset: CGVector(dx: 0.85, dy: 0.5))
            .press(forDuration: 0.01, thenDragTo: chart.coordinate(withNormalizedOffset: CGVector(dx: 0.15, dy: 0.5)))
        let power = app.buttons["preview-page-power"]
        let powerSelected = XCTNSPredicateExpectation(predicate: NSPredicate(format: "value == %@", "Sélectionné"), object: power)
        XCTAssertEqual(XCTWaiter.wait(for: [powerSelected], timeout: 5), .completed)
        let powerChart = app.descendants(matching: .any)["preview-chart-power"].firstMatch
        XCTAssertTrue(powerChart.waitForExistence(timeout: 5))
        powerChart.coordinate(withNormalizedOffset: CGVector(dx: 0.15, dy: 0.5))
            .press(forDuration: 0.01, thenDragTo: powerChart.coordinate(withNormalizedOffset: CGVector(dx: 0.85, dy: 0.5)))
        let heartSelected = XCTNSPredicateExpectation(predicate: NSPredicate(format: "value == %@", "Sélectionné"), object: heart)
        XCTAssertEqual(XCTWaiter.wait(for: [heartSelected], timeout: 5), .completed)
    }


    func test_story_gallery_templates() {
        launch_demo("detail")
        let story = app.buttons["Exporter en story Instagram"]
        XCTAssertTrue(story.waitForExistence(timeout: 12))
        story.tap()
        let share = app.buttons["story-share"]
        XCTAssertTrue(share.waitForExistence(timeout: 10))
        let gallery = app.scrollViews.firstMatch
        XCTAssertTrue(gallery.waitForExistence(timeout: 5))
        for index in 0..<10 {
            let template = app.buttons["story-template-\(index)"]
            func centerIsVisible() -> Bool {
                template.exists && gallery.frame.insetBy(dx: 20, dy: 0).contains(
                    CGPoint(x: template.frame.midX, y: template.frame.midY))
            }
            for _ in 0..<8 where !centerIsVisible() {
                let start = gallery.coordinate(withNormalizedOffset: CGVector(dx: 0.85, dy: 0.5))
                let end = gallery.coordinate(withNormalizedOffset: CGVector(dx: 0.35, dy: 0.5))
                start.press(forDuration: 0.05, thenDragTo: end)
            }
            XCTAssertTrue(centerIsVisible(), "Modèle \(index) inaccessible")
            template.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
            XCTAssertTrue(share.waitForExistence(timeout: 10))
            if index == 3 || index == 8 {
                let attachment = XCTAttachment(screenshot: app.screenshot())
                attachment.name = "Story modèle \(index)"
                attachment.lifetime = .keepAlways
                add(attachment)
            }
        }
    }

}
