import Foundation

/// Version « en clair » de chaque fiche : sans jargon, avec un exemple ou une image, et ce qu'il
/// faut en faire. Les détails techniques restent plus bas dans la fiche.
extension MetricGuide {
    public var plain: String { (Self.plainTexts[id] ?? Self.basicPlainTexts[id]).map { tr(stored: $0) } ?? definition }

    static let plainTexts: [String: String] = [
        "vo2": "C’est la taille de ton moteur. Plus le chiffre est haut, plus ton corps sait utiliser d’oxygène, et plus tu cours vite sans t’épuiser. Autour de 35 à 45 pour un coureur loisir, 50 à 60 pour un bon coureur de club, plus de 70 chez les professionnels. Regarde surtout s’il monte au fil des mois.",
        "vo2-apple": "La même idée, la taille de ton moteur, mais calculée par ta montre. Elle peut différer de celle d’iWorkout : les deux méthodes ne partent pas des mêmes sorties.",
        "vma": "C’est la vitesse que tu peux tenir à fond environ 6 minutes. Elle sert de règle pour tes fractionnés : « 30 secondes à 100 % de VMA » veut dire à cette vitesse-là.",
        "threshold": "Imagine une ligne rouge. En dessous, tu peux courir longtemps en gardant le contrôle. Au-dessus, tes jambes brûlent, ta respiration s’emballe et tu dois bientôt ralentir. Le seuil, c’est cette ligne : l’allure la plus rapide que tu pourrais tenir environ une heure. S’entraîner juste en dessous la repousse, et toutes tes allures deviennent plus faciles.",
        "critical": "Vois ça comme une batterie. Sous ta vitesse critique, elle ne se vide presque pas. Au-dessus, chaque mètre la vide, et quand elle est à plat tu ralentis. La « réserve » est la taille de cette batterie.",
        "endurance": "Certains sont forts sur 5 km puis s’écroulent sur marathon, d’autres l’inverse. Proche de zéro, tu tiens bien la distance. Nettement négatif, tu as de la vitesse mais il te manque des sorties longues.",
        "projection": "Le chrono que tu ferais probablement si tu courais aujourd’hui, sur du plat, par temps frais. C’est une fourchette pour choisir ton allure de départ, pas une promesse.",
        "load": "La note de fatigue d’une séance. Une heure tranquille coûte peu, une heure cœur à fond coûte beaucoup. Tu peux ainsi comparer un footing, un fractionné ou une sortie vélo avec un seul chiffre.",
        "form": "Trois compteurs. Le fond, c’est ce que tu as construit en six semaines : ta condition. La fatigue, c’est ce que tu as accumulé cette semaine. La forme, c’est le fond moins la fatigue. Négative, tu es en train de t’entraîner dur ; positive, tu es frais, idéal le jour d’une course.",
        "ratio": "Compare ta semaine à ton habitude. Autour de 1, tu fais comme d’habitude. À 1,3, tu en fais nettement plus : à surveiller. À 0,7, tu lèves le pied.",
        "monotony": "Est-ce que tes jours se ressemblent trop ? Le corps progresse quand on alterne vrais jours faciles et vrais jours durs. Un chiffre élevé veut dire que tout est au même niveau, ce qui fatigue sans faire progresser.",
        "stress": "Une note simple : 100 points correspondent à une heure à la limite. Un footing d’une heure en vaut environ 50, une sortie longue 120 ou plus.",
        "intensity": "Combien de temps tu passes en facile, en moyen et en dur. Les bons coureurs passent l’essentiel de leur temps en facile, à une allure où ils peuvent parler, et gardent l’énergie pour quelques séances dures.",
        "impact": "Ce que cette séance représente pour toi en ce moment. La même sortie est une broutille pour quelqu’un de très entraîné et un gros effort après une coupure.",
        "recovery-time": "Le temps à attendre avant de refaire une séance difficile. Rien n’empêche un footing tranquille entre-temps.",
        "readiness": "Une batterie, comme celle de ton téléphone. Le matin, elle se remplit selon ta nuit, ton cœur au repos et ta fatigue des derniers jours. Ensuite elle se vide au fil des heures et de tes séances. Haute : bon jour pour une séance dure. Basse : footing facile ou repos.",
        "hrv": "Ton cœur ne bat pas comme un métronome, et c’est bon signe : plus l’écart entre deux battements varie, plus ton corps est détendu et reposé. Quand le chiffre reste sous ton habitude plusieurs jours, tu es souvent fatigué, stressé ou en train de tomber malade.",
        "resting": "Le nombre de battements par minute quand tu ne fais rien. Plus tu es entraîné, plus il est bas. S’il monte de quelques battements pendant plusieurs jours, ton corps réclame du repos.",
        "sleep": "Comme un compte en banque : chaque nuit trop courte creuse le découvert, chaque longue nuit le comble. Ici, tu vois combien d’heures il te manque depuis deux semaines.",
        "heart-recovery": "Après l’effort, plus ton cœur redescend vite, plus il est en forme. Pour comparer, reste debout ou marche de la même façon à chaque fois.",
        "efficiency": "Ta consommation, comme les litres aux 100 pour une voiture. Combien de mètres avances-tu à chaque battement de cœur ? Si le chiffre monte, tu vas aussi loin en te fatiguant moins.",
        "decoupling": "En fin de sortie, ton cœur bat-il plus vite pour la même allure ? Moins de 5 % : ton endurance tient. Plus de 5 % : la sortie était trop longue, trop rapide, ou il faisait chaud.",
        "heart-pace": "À effort identique pour le cœur, cours-tu plus vite qu’avant ? Si oui, tu as progressé, sans avoir besoin de courir une compétition pour le vérifier.",
        "stamina": "La batterie de tes accélérations pendant la séance. Elle se vide quand tu vas vite et se recharge quand tu ralentis. Presque vide, tu étais au bout.",
        "gap": "Une côte ralentit même si tu forces autant. Cette allure efface le relief : c’est celle que tu aurais eue sur du plat avec le même effort.",
        "km-effort": "Une astuce de traileur : 100 mètres de montée fatiguent à peu près autant que 1 km de plat. 10 km avec 300 m de montée valent donc environ 13 km.",
        "vam": "Ta vitesse d’ascenseur : combien de mètres tu prends en hauteur en une heure. 500 est une bonne marche en montagne, 1 000 une montée soutenue en courant.",
        "cadence": "Combien de pas tu fais en une minute. La plupart des coureurs sont entre 160 et 180. De petits pas rapides tapent en général moins fort que de grandes enjambées.",
        "stride": "La longueur de tes pas. Pour aller plus vite, on fait soit plus de pas, soit de plus grands pas.",
        "contact": "Le temps que ton pied reste posé à chaque pas. Plus il est court, plus ta foulée est vive. Il s’allonge quand tu fatigues.",
        "oscillation": "De combien tu rebondis vers le haut à chaque pas. L’énergie dépensée à monter ne te fait pas avancer : moins de rebond, c’est plus économique.",
        "power": "La force que tu mets à avancer, en watts, comme sur un vélo. Pratique en côte : ton allure s’écroule, mais la puissance montre que tu forces autant.",
        "pace-variability": "Cours-tu comme un métronome ? Sous 4 %, ton allure est très régulière. Au-dessus, tu as accéléré et ralenti, ou le parcours était vallonné.",
        "fitness": "Ta forme de fond, celle qui se construit en semaines, pas en jours. Si la courbe monte, tes entraînements paient. Si elle baisse un peu après une coupure, c’est normal, et ça revient vite. À ne pas confondre avec l’énergie du jour, qui dit seulement si tu es reposé aujourd’hui.",
    ]
}
