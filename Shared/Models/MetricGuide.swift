import Foundation

/// Fiche explicative d'une métrique : ce qu'elle dit, comment elle est obtenue et ses limites.
public struct MetricGuide: Identifiable, Hashable, Sendable {
    /// Origine de la valeur, toujours affichée.
    public enum Nature: String, Sendable {
        case measured = "Mesurée"
        case derived = "Calculée"
        case estimated = "Estimée"

        public var label: String { tr(stored: rawValue) }

        public var meaning: String {
            switch self {
            case .measured: tr("Lue directement sur un capteur ou dans Santé.")
            case .derived: tr("Obtenue par calcul à partir de mesures, sans modèle physiologique.")
            case .estimated: tr("Issue d’un modèle : une approximation, pas une mesure.")
            }
        }
    }

    public let id: String
    public let nature: Nature
    /// Textes français d'origine, traduits à la lecture.
    let french: Texts

    struct Texts: Hashable, Sendable {
        let title: String, definition: String, purpose: String, method: String, requires: String, limits: String
        let source: String?
    }

    public var title: String { tr(stored: french.title) }
    public var definition: String { tr(stored: french.definition) }
    public var purpose: String { tr(stored: french.purpose) }
    public var method: String { tr(stored: french.method) }
    public var requires: String { tr(stored: french.requires) }
    public var limits: String { tr(stored: french.limits) }
    public var source: String? { french.source.map { tr(stored: $0) } }

    init(_ id: String, _ title: String, _ nature: Nature, definition: String, purpose: String, method: String, requires: String, limits: String, source: String? = nil) {
        self.id = id
        self.nature = nature
        french = Texts(title: title, definition: definition, purpose: purpose, method: method, requires: requires, limits: limits, source: source)
    }

    public static func find(_ id: String) -> MetricGuide? { all.first { $0.id == id } }

    // MARK: Performance

    public static let effectiveVO2 = MetricGuide("vo2", "VO₂max efficace", .estimated,
        definition: "Le niveau aérobie qui explique tes allures de course, exprimé dans l’unité de la VO₂max (mL/kg/min).",
        purpose: "Suivre ta forme sur une échelle unique, quelle que soit la distance courue.",
        method: "Deux sources combinées : tes efforts maximaux récents, convertis avec les équations de Daniels et Gilbert ; et l’allure à fréquence cardiaque connue de tes sorties sur 42 jours, calée sur ces efforts. Le relief est retiré.",
        requires: "Trois sorties dehors avec fréquence cardiaque sur 42 jours, ou un effort maximal de plus de 3 km sur 90 jours.",
        limits: "Ce n’est pas la VO₂max d’un laboratoire : elle inclut ton économie de course. Une FC maximale mal réglée la décale.",
        source: "Daniels et Gilbert, Oxygen Power, 1979 ; Swain et Leutholtz, 1997, pour la réserve cardiaque.")
    public static let appleVO2 = MetricGuide("vo2-apple", "VO₂max Apple", .estimated,
        definition: "L’estimation calculée par l’Apple Watch pendant les marches et courses en extérieur.",
        purpose: "Repère général de condition cardiorespiratoire, comparable aux tables par âge.",
        method: "Algorithme d’Apple, non reproduit ici. iWorkout affiche la valeur lue dans Santé.",
        requires: "Une Apple Watch et des sorties en extérieur d’au moins 20 minutes.",
        limits: "Elle n’entre pas dans les projections : elle sert de comparaison.")
    public static let aerobicSpeed = MetricGuide("vma", "VMA estimée", .estimated,
        definition: "La plus petite vitesse qui sollicite ta consommation maximale d’oxygène.",
        purpose: "Calibrer les fractionnés courts et exprimer les allures en pourcentage.",
        method: "Vitesse sur plat dont le coût, selon Daniels et Gilbert, égale ta VO₂max efficace.",
        requires: "Une VO₂max efficace.",
        limits: "Un test de terrain (demi-Cooper, VAMEVAL) reste plus direct.")
    public static let threshold = MetricGuide("threshold", "Allure et FC au seuil", .estimated,
        definition: "L’intensité maximale que tu pourrais tenir environ une heure.",
        purpose: "Repère central pour les allures tempo et la charge d’entraînement.",
        method: "Allure : vitesse à la fraction de VO₂max soutenable 60 minutes. Fréquence cardiaque : celle relevée sur tes efforts longs et soutenus, sinon déduite de la relation allure/FC.",
        requires: "Une VO₂max efficace ; pour la FC, des sorties couvrant ces intensités.",
        limits: "Ce n’est pas un dosage de lactate. Chaleur et fatigue décalent la fréquence cardiaque.")
    public static let critical = MetricGuide("critical", "Vitesse et puissance critiques", .estimated,
        definition: "La limite entre un effort stable et un effort qui épuise une réserve (D′ en mètres, W′ en joules).",
        purpose: "Prévoir combien de temps tenir au-dessus de cette limite.",
        method: "Droite ajustée entre la distance (ou le travail) et la durée de tes meilleurs efforts de 3 à 20 minutes sur 90 jours. La pente est la valeur critique, l’ordonnée à l’origine la réserve.",
        requires: "Au moins trois durées avec de vrais efforts soutenus.",
        limits: "Si tu n’as pas couru à fond sur ces durées, la valeur est sous-estimée.",
        source: "Monod et Scherrer, 1965 ; Hughson et coll., 1984.")
    public static let endurance = MetricGuide("endurance", "Indice d’endurance", .estimated,
        definition: "Ta capacité à garder ton niveau quand la distance augmente.",
        purpose: "Savoir s’il faut travailler la vitesse ou la durée.",
        method: "Pente entre ton niveau sur efforts courts et sur efforts longs. Zéro : même niveau à toutes les distances ; négatif : tu perds du niveau sur les longues distances.",
        requires: "Des efforts maximaux récents sur au moins deux distances nettement différentes.",
        limits: "Indicateur propre à iWorkout. Il ne reproduit pas les scores d’endurance des fabricants.")
    public static let projection = MetricGuide("projection", "Projection de course", .estimated,
        definition: "Le temps que tu pourrais réaliser aujourd’hui sur une distance, sur plat et par temps frais.",
        purpose: "Choisir une allure de départ réaliste.",
        method: "Niveau actuel converti en temps, puis corrigé du volume hebdomadaire, de la plus longue sortie et de la fatigue. Sur marathon, modèle de Vickers et Vertosick.",
        requires: "Des sorties récentes avec fréquence cardiaque ou un effort soutenu sur 90 jours.",
        limits: "Fourchette indicative, pas une probabilité. Jamais plafonnée à ton record.",
        source: "Riegel, 1981 ; Vickers et Vertosick, BMC Sports Science, 2016.")

    public static let fitness = MetricGuide("fitness", "Condition physique", .estimated,
        definition: "Ton niveau d’endurance sur la durée, et son évolution sur six semaines.",
        purpose: "Savoir si ton entraînement te fait progresser.",
        method: "Valeur : ta VO₂max efficace, tirée de tes sorties. Tendance : moyenne des trois dernières semaines comparée à celle d’il y a cinq à neuf semaines ; moins de 1,5 % d’écart est considéré comme stable.",
        requires: "Des sorties de course dehors avec fréquence cardiaque, réparties sur six semaines.",
        limits: "Chaleur, fatigue et capteur font varier la valeur d’une semaine à l’autre : seule la tendance compte.")

    // MARK: Charge

    public static let load = MetricGuide("load", "Charge cardiaque (TRIMP)", .derived,
        definition: "Le produit de la durée par l’intensité cardiaque, pondéré pour que les hautes intensités comptent davantage.",
        purpose: "Comparer des séances différentes avec une seule unité.",
        method: "TRIMP exponentiel de Banister : minutes × réserve cardiaque × 0,64·e^(1,92·réserve) chez l’homme, 0,86·e^(1,67·réserve) chez la femme.",
        requires: "La fréquence cardiaque sur 80 % du temps actif. Sinon la charge est estimée d’après tes séances du même sport, et signalée.",
        limits: "Peu adaptée au renforcement et aux sprints, où la fréquence cardiaque réagit tard.",
        source: "Banister, 1991 ; Morton et coll., 1990.")
    public static let form = MetricGuide("form", "Fond, fatigue et forme", .estimated,
        definition: "Fond : charge moyenne pondérée sur 42 jours. Fatigue : la même sur 7 jours. Forme : fond moins fatigue, la veille.",
        purpose: "Doser les blocs d’entraînement et arriver frais le jour d’une course.",
        method: "Moyennes exponentielles de la charge quotidienne, constantes de 42 et 7 jours.",
        requires: "42 jours d’historique ; avant, la zone est grisée.",
        limits: "Une forme positive ne garantit pas une performance. Sommeil et stress n’y figurent pas.",
        source: "Modèle à deux composantes de Banister, 1975.")
    public static let ratio = MetricGuide("ratio", "Ratio de charge", .derived,
        definition: "La fatigue (7 jours) rapportée au fond (42 jours).",
        purpose: "Repérer une montée en charge plus rapide que d’habitude.",
        method: "Division des deux moyennes exponentielles.",
        requires: "42 jours d’historique.",
        limits: "Le lien entre ce ratio et les blessures est discuté : aucun seuil universel n’est affiché comme un danger.",
        source: "Impellizzeri et coll., 2020, sur les limites du ratio aigu/chronique.")
    public static let monotony = MetricGuide("monotony", "Monotonie et contrainte", .derived,
        definition: "Monotonie : charge quotidienne moyenne divisée par son écart type sur 7 jours. Contrainte : monotonie × charge de la semaine.",
        purpose: "Vérifier l’alternance entre jours faciles et exigeants.",
        method: "Calcul sur les sept derniers jours, repos compris.",
        requires: "Une semaine de séances avec fréquence cardiaque.",
        limits: "Non définie si les sept jours sont identiques.",
        source: "Foster, 1998.")
    public static let stressPoints = MetricGuide("stress", "Points de seuil", .derived,
        definition: "La charge d’une séance, avec 100 points pour une heure courue au seuil.",
        purpose: "Lire une séance d’un coup d’œil, comme les scores fondés sur la puissance.",
        method: "TRIMP de la séance ÷ TRIMP d’une heure à ta FC au seuil × 100.",
        requires: "Fréquence cardiaque et FC au seuil.",
        limits: "Équivalent documenté, calculé sur la fréquence cardiaque : ce n’est pas le TSS®, fondé sur la puissance.")
    public static let intensity = MetricGuide("intensity", "Répartition des intensités", .derived,
        definition: "Le temps passé en intensité facile, modérée et élevée sur 28 jours.",
        purpose: "Vérifier que la base facile domine.",
        method: "Bornes à 89 % et 102 % de ta FC au seuil.",
        requires: "La fréquence cardiaque pendant les séances.",
        limits: "Le début d’un effort bref est compté trop bas : le cœur réagit avec retard.",
        source: "Seiler, 2010, sur les trois domaines d’intensité.")
    public static let impact = MetricGuide("impact", "Impact de la séance", .derived,
        definition: "La charge de la séance rapportée à ton fond du moment.",
        purpose: "Situer une séance : entretien, développement ou surcharge.",
        method: "Charge ÷ fond de la veille. Moins de 0,5 : légère ; jusqu’à 1,5 : entretien ; jusqu’à 3 : développement ; au-delà : très exigeante. Le temps est réparti sous, entre et au-dessus de tes deux seuils.",
        requires: "42 jours d’historique.",
        limits: "Bornes propres à iWorkout. Ne reproduit pas le Training Effect® de Garmin.")
    public static let recoveryTime = MetricGuide("recovery-time", "Temps de récupération", .estimated,
        definition: "Le délai avant que ta fatigue modélisée redescende au niveau de ton fond.",
        purpose: "Placer la prochaine séance exigeante.",
        method: "Déduit des deux décroissances exponentielles de la charge, sans nouvel entraînement.",
        requires: "42 jours d’historique.",
        limits: "Ne mesure ni les muscles ni le sommeil : ce sont tes sensations qui tranchent.")

    // MARK: Récupération

    public static let readiness = MetricGuide("readiness", "Énergie du jour", .estimated,
        definition: "Ta récupération du matin, établie sur quatre repères comparés à ton habitude (variabilité cardiaque, FC au repos, sommeil et charge), puis ce qu’il en reste au fil de la journée.",
        purpose: "Décider entre une séance exigeante et une séance facile.",
        method: "Chaque repère vaut 70 à ton habitude, 100 à un écart type favorable, 0 à deux et demi défavorables. Moyenne pondérée : 30 % variabilité, 20 % FC au repos, 25 % sommeil, 25 % charge. Dans la journée, l’estimation baisse de 3 points par heure d’éveil et, pour chaque séance, de 12 points multipliés par sa charge rapportée à ta charge quotidienne habituelle (40 au plus).",
        requires: "14 jours de référence et 3 mesures cette semaine. Sans mesure nocturne, aucune valeur n’est donnée.",
        limits: "Indicateur propre à iWorkout, sans valeur médicale. La baisse dans la journée est une estimation, pas une mesure : une sieste, un repas ou le stress ne sont pas pris en compte.",
        source: "Plews et coll., 2013, pour la moyenne sur 7 jours de la variabilité.")
    public static let variability = MetricGuide("hrv", "Variabilité cardiaque (SDNN)", .measured,
        definition: "L’irrégularité naturelle du temps entre deux battements, la nuit.",
        purpose: "Une baisse durable accompagne souvent la fatigue, le stress ou une maladie.",
        method: "Médiane des mesures SDNN de l’Apple Watch pendant la nuit, moyennée sur 7 jours et comparée aux 60 jours précédents.",
        requires: "Porter la montre la nuit.",
        limits: "Une valeur isolée ne veut rien dire : seule la tendance compte. SDNN et rMSSD d’autres marques ne se comparent pas.")
    public static let restingHeart = MetricGuide("resting", "FC au repos", .measured,
        definition: "La fréquence cardiaque au repos calculée chaque jour par l’Apple Watch.",
        purpose: "Une hausse durable peut signaler fatigue, chaleur ou maladie.",
        method: "Moyenne sur 7 jours comparée aux 60 jours précédents.",
        requires: "Porter la montre au quotidien.",
        limits: "Sensible à l’alcool, à la chaleur et au stress.")
    public static let sleep = MetricGuide("sleep", "Sommeil et dette", .derived,
        definition: "Le sommeil manquant cumulé sur 14 nuits, les nuits longues venant en déduction.",
        purpose: "Repérer un manque qui s’installe.",
        method: "Besoin : ta médiane sur 60 nuits, bornée entre 7 et 9 heures.",
        requires: "Au moins 7 nuits mesurées, dont 5 sur deux semaines.",
        limits: "Le besoin réel est individuel. Les nuits sans montre sont ignorées.",
        source: "Hirshkowitz et coll., National Sleep Foundation, 2015.")
    public static let heartRecovery = MetricGuide("heart-recovery", "Récupération cardiaque", .measured,
        definition: "La baisse de fréquence cardiaque 1, 2 et 3 minutes après l’arrêt.",
        purpose: "Suivre l’adaptation à l’entraînement, à effort final comparable.",
        method: "Différence entre la fin de séance et chaque minute.",
        requires: "Garder la montre au poignet après l’arrêt.",
        limits: "Dépend beaucoup de l’intensité des dernières minutes et de la position.")

    // MARK: Cardio et efficacité

    public static let efficiency = MetricGuide("efficiency", "Efficacité cardiaque", .derived,
        definition: "Les mètres parcourus à chaque battement, relief retiré.",
        purpose: "Suivre le progrès aérobie sur des sorties faciles comparables.",
        method: "Distance équivalente à plat ÷ nombre de battements.",
        requires: "Distance et fréquence cardiaque.",
        limits: "Varie avec l’allure : compare des sorties semblables.")
    public static let decoupling = MetricGuide("decoupling", "Découplage allure/FC", .derived,
        definition: "La perte d’efficacité entre les deux moitiés d’une sortie.",
        purpose: "Moins de 5 % sur une sortie longue régulière indique une bonne endurance de base.",
        method: "Rapport vitesse/FC de la seconde moitié comparé à la première.",
        requires: "20 minutes au moins, avec fréquence cardiaque continue.",
        limits: "Sans intérêt sur un fractionné. La chaleur l’augmente.",
        source: "Friel, sur le découplage aérobie.")
    public static let heartPace = MetricGuide("heart-pace", "Allure à FC identique", .derived,
        definition: "Ton allure moyenne à une même fréquence cardiaque, à deux périodes différentes.",
        purpose: "La preuve la plus directe d’un progrès aérobie.",
        method: "Minutes courues à ±5 bpm, relief retiré, échauffement exclu.",
        requires: "Trois sorties sur chaque période.",
        limits: "Chaleur, fatigue et capteur influencent la fréquence cardiaque.")
    public static let stamina = MetricGuide("stamina", "Réserve au-dessus du seuil", .estimated,
        definition: "La distance que tu peux encore courir au-dessus de ta vitesse critique avant de devoir ralentir, en part de ta réserve D′.",
        purpose: "Voir quand une séance de fractionné ou une course t’a vraiment vidé, et si les récupérations suffisaient.",
        method: "Au-dessus de la vitesse critique, la réserve baisse de la distance excédentaire. En dessous, elle remonte, plus vite si l’allure est lente. Relief retiré, pas de 15 secondes.",
        requires: "Une vitesse critique connue à la date de la séance et deux minutes courues au-dessus.",
        limits: "Ne dit rien de la fatigue d’une longue sortie sous le seuil. Une vitesse critique sous-estimée vide la réserve trop tôt. Ne reproduit pas Stamina® de Garmin.",
        source: "Modèle W′bal de Skiba et coll., 2012 et 2015, appliqué à la vitesse.")

    // MARK: Terrain et technique

    public static let gradeAdjusted = MetricGuide("gap", "Allure équivalente à plat", .estimated,
        definition: "L’allure que ton effort aurait donnée sur le plat.",
        purpose: "Comparer des sorties vallonnées et plates.",
        method: "Coût énergétique de la course selon la pente, par tronçons d’environ 60 m.",
        requires: "Un tracé GPS avec altitude, recalé sur l’altimètre de la montre s’il existe.",
        limits: "Le modèle vient de coureurs de montagne sur tapis : il surestime l’avantage des descentes raides.",
        source: "Minetti et coll., Journal of Applied Physiology, 2002.")
    public static let flatEquivalent = MetricGuide("km-effort", "Équivalent plat (km-effort)", .derived,
        definition: "La distance plate qui représente le même effort que ta sortie vallonnée.",
        purpose: "Comparer des parcours au relief différent.",
        method: "Distance + dénivelé positif × 10 : 100 m de montée comptent pour 1 km.",
        requires: "Une distance et un dénivelé positif.",
        limits: "Convention simple : la raideur, la technique et les descentes ne changent pas le résultat.",
        source: "Convention du kilomètre-effort, usuelle en trail.")
    public static let ascentRate = MetricGuide("vam", "Vitesse ascensionnelle", .derived,
        definition: "Les mètres de dénivelé gravis par heure.",
        purpose: "Comparer des montées de longueurs différentes.",
        method: "Dénivelé de la montée ÷ durée, sur les montées d’au moins 15 m à 3 %.",
        requires: "Altitude et chronologie.",
        limits: "Une pente plus raide donne une vitesse ascensionnelle plus élevée au même effort.")
    public static let cadence = MetricGuide("cadence", "Cadence", .measured,
        definition: "Le nombre de pas par minute, les deux pieds compris.",
        purpose: "Observer ta réponse à l’allure et à la fatigue.",
        method: "Compteur de pas de la montre.",
        requires: "Une séance enregistrée avec la montre.",
        limits: "Aucune cadence idéale universelle : elle dépend de la taille et de l’allure.")
    public static let stride = MetricGuide("stride", "Longueur de foulée", .measured,
        definition: "La distance entre deux appuis successifs.",
        purpose: "Avec la cadence, elle explique toute variation de vitesse.",
        method: "Mesure de l’Apple Watch, ou distance ÷ pas.",
        requires: "watchOS 9 ou plus récent, en extérieur.",
        limits: "Diminue en montée et avec la fatigue.")
    public static let contact = MetricGuide("contact", "Temps de contact au sol", .measured,
        definition: "La durée d’appui de chaque pied, en millisecondes.",
        purpose: "Il s’allonge souvent avec la fatigue.",
        method: "Mesure de l’Apple Watch.",
        requires: "watchOS 9 ou plus récent.",
        limits: "Dépend d’abord de l’allure. L’équilibre gauche/droite n’est pas fourni par l’Apple Watch.")
    public static let oscillation = MetricGuide("oscillation", "Oscillation et ratio vertical", .measured,
        definition: "Le rebond du buste à chaque foulée ; le ratio le rapporte à la longueur de foulée.",
        purpose: "Un ratio plus bas signifie moins de rebond pour avancer autant.",
        method: "Oscillation mesurée par la montre ÷ longueur de foulée.",
        requires: "watchOS 9 ou plus récent.",
        limits: "À comparer à la même allure.")
    public static let power = MetricGuide("power", "Puissance de course", .estimated,
        definition: "La puissance mécanique estimée par l’Apple Watch, en watts.",
        purpose: "Réagit immédiatement en côte et face au vent.",
        method: "Algorithme d’Apple. Les W/kg utilisent le poids enregistré dans Santé.",
        requires: "watchOS 9 ou plus récent, en extérieur.",
        limits: "Ne se compare pas d’une marque à l’autre.")
    public static let variability5 = MetricGuide("pace-variability", "Régularité de l’allure", .derived,
        definition: "La dispersion de l’allure d’un kilomètre à l’autre.",
        purpose: "Une course bien gérée reste sous 3 à 4 % sur parcours plat.",
        method: "Écart type des temps au kilomètre ÷ moyenne. La note de régularité sur 100 est 100 moins ce pourcentage.",
        requires: "Trois kilomètres complets.",
        limits: "Le relief l’augmente.")

    public static let all: [MetricGuide] = basics + [fitness, effectiveVO2, appleVO2, aerobicSpeed, threshold, critical, endurance, projection,
        load, form, ratio, monotony, stressPoints, intensity, impact, recoveryTime,
        readiness, variability, restingHeart, sleep, heartRecovery,
        efficiency, decoupling, heartPace, stamina,
        gradeAdjusted, flatEquivalent, ascentRate, cadence, stride, contact, oscillation, power, variability5]
}
