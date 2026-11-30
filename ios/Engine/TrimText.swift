import Foundation

// Trim Designer text in English and Canadian French (Québec trade terms).
// English text is the key; `french` holds the translation. PDF language is chosen separately from the app's.

enum TrimLanguage: String, Codable, CaseIterable, Identifiable {
    case en, fr
    var id: String { rawValue }

    /// The phone's language: French if the first preferred language is French, otherwise English.
    static var device: TrimLanguage {
        (Locale.preferredLanguages.first ?? "en").lowercased().hasPrefix("fr") ? .fr : .en
    }
}

/// Translates English text. `{0}`, `{1}`… are replaced by the arguments.
func tr(_ english: String, _ language: TrimLanguage, _ args: String...) -> String {
    var s = language == .fr ? (TrimL10n.french[english] ?? english) : english
    for (i, a) in args.enumerated() { s = s.replacingOccurrences(of: "{\(i)}", with: a) }
    return s
}

enum TrimNames {
    static func material(_ m: MaterialSpec, _ l: TrimLanguage) -> String {
        switch m.material {
        case .aluminum: return tr("Aluminum", l)
        case .galvanized: return tr("Galvanized steel", l)
        case .paintedSteel: return tr("Painted steel", l)
        case .stainless: return tr("Stainless steel", l)
        case .copper: return tr("Copper", l)
        case .custom: return m.customMaterial.isEmpty ? tr("Custom material", l) : m.customMaterial
        }
    }

    static func material(_ m: TrimMaterial, _ l: TrimLanguage) -> String {
        material(MaterialSpec(material: m), l)
    }

    static func colour(_ m: MaterialSpec, _ l: TrimLanguage) -> String {
        switch m.colour {
        case .black: return tr("Black", l)
        case .white: return tr("White", l)
        case .grey: return tr("Grey", l)
        case .brown: return tr("Brown", l)
        case .natural: return tr("Natural metal", l)
        case .custom: return m.customColour.isEmpty ? tr("Custom colour", l) : m.customColour
        }
    }

    static func colour(_ c: TrimColour, _ l: TrimLanguage) -> String {
        colour(MaterialSpec(colour: c), l)
    }

    static func gloss(_ g: TrimGloss, _ l: TrimLanguage) -> String {
        switch g {
        case .unspecified: return tr("Not specified", l)
        case .matte: return tr("Matte", l)
        case .satin: return tr("Satin", l)
        case .gloss: return tr("Gloss", l)
        }
    }

    static func coating(_ c: CoatingSides, _ l: TrimLanguage) -> String {
        switch c {
        case .unspecified: return tr("Not specified", l)
        case .single: return tr("One side", l)
        case .double: return tr("Both sides", l)
        }
    }

    static func hem(_ h: HemType, _ l: TrimLanguage) -> String {
        switch h {
        case .closed: return tr("Closed hem", l)
        case .open: return tr("Open hem", l)
        case .teardrop: return tr("Teardrop hem", l)
        case .angledReturn: return tr("Angled return", l)
        case .partialFold: return tr("Partial fold", l)
        case .doubleFold: return tr("Double fold", l)
        case .custom: return tr("Custom folded edge", l)
        case .dripKick: return tr("Drip kick", l)
        }
    }

    static func reference(_ r: MeasurementReference, _ l: TrimLanguage) -> String {
        switch r {
        case .outside: return tr("Outside dimensions", l)
        case .inside: return tr("Inside dimensions", l)
        case .centerline: return tr("Centreline dimensions", l)
        case .tangent: return tr("Straight (tangent) lengths", l)
        }
    }

    static func method(_ m: OrderMethod, _ l: TrimLanguage) -> String {
        switch m {
        case .linear: return tr("Linear footage", l)
        case .pieces: return tr("Pieces", l)
        case .coverage: return tr("Coverage", l)
        }
    }

    static func status(_ s: TrimStatus, _ l: TrimLanguage) -> String {
        switch s {
        case .ready: return tr("Ready for quotation", l)
        case .review: return tr("Review required", l)
        case .invalid: return tr("Invalid geometry", l)
        }
    }

    static func end(_ e: TrimEnd, _ l: TrimLanguage) -> String {
        e == .start ? tr("Start", l) : tr("End", l)
    }

    static func template(_ t: TrimTemplate, _ l: TrimLanguage) -> String {
        switch t {
        case .lFlashing: return tr("L flashing", l)
        case .zFlashing: return tr("Z flashing", l)
        case .uChannel: return tr("U channel", l)
        case .jChannel: return tr("J channel", l)
        case .insideCorner: return tr("Inside corner", l)
        case .outsideCorner: return tr("Outside corner", l)
        case .parapetCap: return tr("Parapet cap", l)
        case .dripEdge: return tr("Drip edge", l)
        case .windowHead: return tr("Window head flashing", l)
        case .windowSill: return tr("Window sill flashing", l)
        case .baseFlashing: return tr("Base flashing", l)
        case .hatChannel: return tr("Hat channel", l)
        case .fascia: return tr("Custom fascia", l)
        case .custom: return tr("Custom profile", l)
        }
    }

    /// The finish label written on drawings: BLACK, NOIR, or the custom colour name, in capitals.
    static func finishLabel(_ m: MaterialSpec, _ l: TrimLanguage) -> String {
        colour(m, l).uppercased(with: Locale(identifier: l == .fr ? "fr_CA" : "en_CA"))
    }
}

enum TrimL10n {
    static let french: [String: String] = [
        // Materials, colours, finishes
        "Aluminum": "Aluminium",
        "Galvanized steel": "Acier galvanisé",
        "Painted steel": "Acier prépeint",
        "Stainless steel": "Acier inoxydable",
        "Copper": "Cuivre",
        "Custom material": "Matériau personnalisé",
        "Black": "Noir",
        "White": "Blanc",
        "Grey": "Gris",
        "Brown": "Brun",
        "Natural metal": "Métal naturel",
        "Custom colour": "Couleur personnalisée",
        "Not specified": "Non précisé",
        "Matte": "Mat",
        "Satin": "Satiné",
        "Gloss": "Lustré",
        "One side": "Un côté",
        "Both sides": "Deux côtés",
        // Hems
        "Closed hem": "Ourlet fermé",
        "Open hem": "Ourlet ouvert",
        "Teardrop hem": "Ourlet en goutte",
        "Angled return": "Retour en angle",
        "Partial fold": "Pli partiel",
        "Double fold": "Double pli",
        "Custom folded edge": "Pli personnalisé",
        "Drip kick": "Larmier",
        // References
        "Outside dimensions": "Dimensions extérieures",
        "Inside dimensions": "Dimensions intérieures",
        "Centreline dimensions": "Dimensions à l'axe",
        "Straight (tangent) lengths": "Longueurs droites (tangentes)",
        "Linear footage": "Pieds linéaires",
        "Pieces": "Morceaux",
        "Coverage": "Couverture",
        "Ready for quotation": "Prêt pour soumission",
        "Review required": "À vérifier",
        "Invalid geometry": "Géométrie invalide",
        "Start": "Début",
        "End": "Fin",
        // Templates
        "L flashing": "Solin en L",
        "Z flashing": "Solin en Z",
        "U channel": "Profilé en U",
        "J channel": "Moulure en J",
        "Inside corner": "Coin intérieur",
        "Outside corner": "Coin extérieur",
        "Parapet cap": "Couronnement de parapet",
        "Drip edge": "Larmier de toit",
        "Window head flashing": "Solin de tête de fenêtre",
        "Window sill flashing": "Solin d'appui de fenêtre",
        "Base flashing": "Solin de base",
        "Hat channel": "Profilé oméga",
        "Custom fascia": "Fascia sur mesure",
        "Custom profile": "Profil sur mesure",
        // Validation
        "Draw at least one section": "Dessinez au moins une section",
        "Material thickness must be more than zero": "L'épaisseur doit être plus grande que zéro",
        "Material thickness is unusually thick for trim — check it": "L'épaisseur est inhabituelle pour une moulure — vérifiez-la",
        "Material thickness isn't set": "L'épaisseur du matériau n'est pas indiquée",
        "Inside bend radius can't be negative": "Le rayon intérieur ne peut pas être négatif",
        "K-factor must be between 0 and 1": "Le facteur K doit être entre 0 et 1",
        "Section {0} needs a length more than zero": "La section {0} doit avoir une longueur plus grande que zéro",
        "Section {0} is too short for its bends at this thickness": "La section {0} est trop courte pour ses plis à cette épaisseur",
        "Section {0} is shorter than your shop's minimum flange": "La section {0} est plus courte que le rebord minimum de l'atelier",
        "The angle at the start of section {0} must be between 0° and 180°": "L'angle au début de la section {0} doit être entre 0° et 180°",
        "The folded edge needs a length more than zero": "Le pli doit avoir une longueur plus grande que zéro",
        "The folded edge is as long as the section it folds onto": "Le pli est aussi long que la section sur laquelle il se replie",
        "Enter the opening for this hem": "Indiquez l'ouverture de cet ourlet",
        "The fold angle must be between 0° and 180°": "L'angle du pli doit être entre 0° et 180°",
        "The profile crosses over itself": "Le profil se croise lui-même",
        "Choose which side is finished": "Choisissez le côté fini",
        "Name the custom material": "Nommez le matériau personnalisé",
        "Name the custom colour": "Nommez la couleur personnalisée",
        "The flat width is wider than your stock": "Le développé est plus large que votre matériau",
        "Overlap can't be negative": "Le chevauchement ne peut pas être négatif",
        "Waste can't be negative": "La perte ne peut pas être négative",
        "Enter how much to order": "Indiquez la quantité à commander",
        "Piece counts and lengths can't be negative": "Les quantités et longueurs ne peuvent pas être négatives",
        "The overlap must be shorter than the pieces": "Le chevauchement doit être plus court que les morceaux",
        "Some pieces are longer than your shop's maximum": "Certains morceaux dépassent la longueur maximale de l'atelier",
        "Enter the stock piece length": "Indiquez la longueur des morceaux en stock",
        "Material thickness": "Épaisseur du matériau",
        "Inside bend radius": "Rayon de pli intérieur",
        "K-factor": "Facteur K",
        "Hem allowance from your shop": "Tolérance d'ourlet de votre atelier",
        // App screens
        "(copy)": "(copie)",
        "15° clockwise": "15° horaire",
        "15° counter-clockwise": "15° antihoraire",
        "180°": "180°",
        "45° clockwise": "45° horaire",
        "45° counter-clockwise": "45° antihoraire",
        "90° clockwise": "90° horaire",
        "90° counter-clockwise": "90° antihoraire",
        "A complete drawing isn't a fabrication approval. Confirm with your shop.": "Un dessin complet n'est pas une approbation de fabrication. Confirmez avec votre atelier.",
        "A total length; the supplier cuts it.": "Une longueur totale; le fournisseur la coupe.",
        "Add": "Ajouter",
        "Add a piece length": "Ajouter une longueur",
        "Add a separate run": "Ajouter un parcours séparé",
        "Add at end": "Ajouter à la fin",
        "Add at start": "Ajouter au début",
        "Add trim": "Ajouter une moulure",
        "Angle": "Angle",
        "Angle step": "Pas d'angle",
        "At the end": "À la fin",
        "At the start": "Au début",
        "Back side": "Endos",
        "Bend between sections {0} and {1}": "Pli entre les sections {0} et {1}",
        "Bend from flat: {0}": "Pli à partir du plat : {0}",
        "Black and white": "Noir et blanc",
        "Cancel": "Annuler",
        "Change options": "Changer les options",
        "Changing this keeps the numbers you typed and redraws the part from them. Outside dimensions are the usual way to order.": "Changer ceci garde les mesures entrées et redessine la pièce à partir d'elles. On commande habituellement aux dimensions extérieures.",
        "Choose": "Choisir",
        "Clockwise": "Horaire",
        "Colour and finish": "Couleur et fini",
        "Colour name": "Nom de la couleur",
        "Counter-clockwise": "Antihoraire",
        "Create PDF": "Créer le PDF",
        "Decimal inches": "Pouces décimaux",
        "Delete": "Supprimer",
        "Direction": "Sens",
        "Done": "OK",
        "Drag the label to move it. The finish itself doesn't move.": "Glissez l'étiquette pour la déplacer. Le fini lui-même ne bouge pas.",
        "Draw": "Dessiner",
        "Rotate 90°": "Pivoter 90°",
        "A section is steeper than 75°: check it.": "Une section a plus de 75° de pente : vérifiez-la.",
        "Add section": "Ajouter une section",
        "Advanced settings": "Réglages avancés",
        "Angle from the stud edge": "Angle depuis le chant du montant",
        "Asymmetrical gable wall": "Pignon asymétrique",
        "At the slope change": "Au changement de pente",
        "Both": "Les deux",
        "Both heights": "Deux hauteurs",
        "Bottom plate thickness": "Épaisseur de la lisse basse",
        "Bottom plates": "Lisses basses",
        "Centre": "Centre",
        "Check the pitch or angle.": "Vérifiez la pente ou l'angle.",
        "Check where the top plates meet: the joint couldn't be worked out exactly.": "Vérifiez la jonction des sablières : elle n'a pas pu être calculée exactement.",
        "Clear stud height": "Hauteur libre des montants",
        "Custom": "Personnalisé",
        "Custom multi-slope wall": "Mur à pentes multiples",
        "Cut angle": "Angle de coupe",
        "Cut angle from square": "Angle de coupe depuis l'équerre",
        "Double": "Double",
        "Edge": "Rive",
        "End height": "Hauteur aux bouts",
        "End studs": "Montants d'extrémité",
        "Ending height": "Hauteur à la fin",
        "Enlarge": "Agrandir",
        "Enter the wall heights.": "Entrez les hauteurs du mur.",
        "Enter the wall length.": "Entrez la longueur du mur.",
        "Enter the wall measurements to see the framing.": "Entrez les mesures du mur pour voir la charpente.",
        "Every section needs a run.": "Chaque section doit avoir une course.",
        "Finished lengths, not stock boards to buy. Top plates: plumb cut at the wall ends, mitred where slopes meet.": "Longueurs finies, pas les planches à acheter. Sablières : coupe d'aplomb aux bouts du mur, en onglet où les pentes se rencontrent.",
        "First layout offset": "Décalage du premier repère",
        "Framing geometry and quantities only: not a structural or code check.": "Géométrie et quantités seulement : aucune vérification de structure ou de code.",
        "Gable": "Pignon",
        "Heights are": "Les hauteurs sont",
        "Heights must be more than 0.": "Les hauteurs doivent être plus que 0.",
        "High height": "Hauteur haute",
        "High side": "Côté haut",
        "High side left": "Côté haut à gauche",
        "High side right": "Côté haut à droite",
        "Horizontal run": "Course horizontale",
        "Known height": "Hauteur connue",
        "LONG": "LONG",
        "Layout from": "Repères depuis",
        "Layout mark": "Repère",
        "Left end": "Bout gauche",
        "Left height": "Hauteur à gauche",
        "Long / short": "Long / court",
        "Long point on the left edge (the wall rises to the left). The angle from square is your saw setting with the stud flat on the saw, face up.": "Pointe longue sur la rive gauche (le mur monte vers la gauche). L'angle depuis l'équerre est le réglage de la scie, montant à plat sur la scie.",
        "Long point on the right edge (the wall rises to the right). The angle from square is your saw setting with the stud flat on the saw, face up.": "Pointe longue sur la rive droite (le mur monte vers la droite). L'angle depuis l'équerre est le réglage de la scie, montant à plat sur la scie.",
        "Low height": "Hauteur basse",
        "Lumber size": "Dimension du bois",
        "Marks are {0}, to the stud {1}. Tap a stud for its cut.": "Repères {0}, à la {1} du montant. Touchez un montant pour sa coupe.",
        "Marks to the stud": "Repères au montant",
        "Material summary": "Résumé des matériaux",
        "Mirror the wall": "Inverser le mur",
        "Move down": "Descendre",
        "Move up": "Monter",
        "Next": "Suivant",
        "None": "Aucune",
        "Off-centre": "Décentré",
        "On centre": "Centre à centre",
        "Overall framed height": "Hauteur hors tout",
        "Overall height runs from under the bottom plate to the top of the top plates. Sloped plates take off their thickness ÷ cos(slope), measured square to the slope.": "La hauteur hors tout va du dessous de la lisse basse au dessus des sablières. Les sablières en pente retirent leur épaisseur ÷ cos(pente), mesurée d'équerre avec la pente.",
        "Overall wall length": "Longueur totale du mur",
        "Peak from the left": "Faîte depuis la gauche",
        "Peak height": "Hauteur au faîte",
        "Pitch": "Pente",
        "Pitch (rise per 12)": "Pente (montée sur 12)",
        "Plate length, total": "Longueur totale des lisses",
        "Previous": "Précédent",
        "Rake": "Rampant",
        "Rake, gable and multi-slope walls: studs and plates": "Murs rampants, pignons et pentes multiples : montants et lisses",
        "Regular studs": "Montants réguliers",
        "Remove": "Retirer",
        "Right end": "Bout droit",
        "Right height": "Hauteur à droite",
        "Roof pitch": "Pente du toit",
        "SHORT": "COURT",
        "Share cut list": "Partager la liste de coupe",
        "Show": "Afficher",
        "Show all {0} studs": "Afficher les {0} montants",
        "Show less": "Afficher moins",
        "Single": "Simple",
        "Slope angle": "Angle de pente",
        "Some studs sit across a slope change: special cut.": "Des montants sont sous un changement de pente : coupe spéciale.",
        "Special cut: the top of the wall changes slope above this stud, so it needs two cuts. Check the fit against the plates.": "Coupe spéciale : le dessus du mur change de pente au-dessus de ce montant, il faut deux coupes. Vérifiez l'ajustement aux sablières.",
        "Square cut: both edges the same length.": "Coupe d'équerre : les deux rives ont la même longueur.",
        "Standard rake wall": "Mur rampant",
        "Starting height": "Hauteur de départ",
        "Stud #{0}": "Montant n° {0}",
        "Stud cut list": "Liste de coupe des montants",
        "Stud depth": "Profondeur du montant",
        "Stud length, total": "Longueur totale des montants",
        "Stud spacing has to be more than the stud width.": "L'espacement doit être plus grand que l'épaisseur du montant.",
        "Stud thickness": "Épaisseur du montant",
        "Studs required": "Montants requis",
        "Symmetrical gable wall": "Pignon symétrique",
        "The peak has to be inside the wall.": "Le faîte doit être dans le mur.",
        "The peak is centred.": "Le faîte est centré.",
        "The peak must be at least as high as the ends.": "Le faîte doit être au moins aussi haut que les bouts.",
        "The plates are thicker than the wall is tall.": "Les lisses sont plus épaisses que la hauteur du mur.",
        "The wall is too short for its end studs.": "Le mur est trop court pour ses montants d'extrémité.",
        "Top plate thickness": "Épaisseur de la sablière",
        "Top plate {0}": "Sablière {0}",
        "Top plates": "Sablières",
        "Total studs": "Total des montants",
        "Upper profile": "Profil du haut",
        "Wall area": "Surface du mur",
        "Wall framing": "Charpente de mur",
        "Wall length": "Longueur du mur",
        "centre": "centre",
        "edge": "rive",
        "end": "bout",
        "from square": "depuis l'équerre",
        "from the left": "depuis la gauche",
        "from the right": "depuis la droite",
        "{0} studs": "{0} montants",
        "run": "course",
        "Stud": "Montant",
        "Mark": "Repère",
        "Long point": "Pointe longue",
        "Short point": "Pointe courte",
        "Special cut": "Coupe spéciale",
        "Bottom plate": "Lisse basse",
        "Top plate {0}, section {1}": "Sablière {0}, section {1}",
        "verify": "à vérifier",
        "Fold": "Replier",
        "Tap a corner to fold it back (tap it again to unfold).": "Touchez un coin pour le replier (touchez-le encore pour le déplier).",
        "Feet needed": "Pieds nécessaires",
        "Pieces of 10'": "Pièces de 10'",
        "Trim is made in 10' pieces: 100' is 10 pieces. Anything else rounds up to whole pieces.": "Les moulures se font en pièces de 10' : 100' donne 10 pièces. Le reste est arrondi à la pièce entière.",
        "Hide keypad": "Masquer le clavier",
        "Details": "Détails",
        "More": "Plus",
        "Thickness, colour code, finish, shop data, several lengths, overlaps and waste.": "Épaisseur, code de couleur, fini, données d'atelier, plusieurs longueurs, chevauchements et perte.",
        "More details": "Plus de détails",
        "More options": "Plus d'options",
        "Thickness, colour code, finish, coating, shop data.": "Épaisseur, code de couleur, fini, revêtement, données d'atelier.",
        "Several lengths, separate runs, overlaps and waste.": "Plusieurs longueurs, sections séparées, chevauchements et perte.",
        "Before waste": "Avant la perte",
        "Each material has its own gauge chart (nominal thicknesses); check with your supplier.": "Chaque matériau a son propre tableau de calibres (épaisseurs nominales); vérifiez avec votre fournisseur.",
        "Fold back (180°)": "Repli (180°)",
        "Tap a section to type its length, or a corner for its angle. Drag a line to turn it to a new angle, or a loose end to turn and stretch it (it snaps to 90° and 45°).": "Touchez une section pour entrer sa longueur, ou un coin pour son angle. Glissez une ligne pour changer son angle, ou un bout libre pour le tourner et l'allonger (s'aligne à 90° et 45°).",
        "Tap a corner": "Touchez un coin",
        "Tap a corner to type its angle.": "Touchez un coin pour entrer son angle.",
        "Tap a section to type its length, or a corner for its angle. Draw: tap each corner. Freehand: draw with your finger.": "Touchez une section pour entrer sa longueur, ou un coin pour son angle. Dessiner : touchez chaque coin. Main levée : dessinez avec le doigt.",
        "Draw a custom profile": "Dessiner un profil sur mesure",
        "Drawing": "Dessin",
        "Drawings are schematic. Written dimensions govern.": "Les dessins sont schématiques. Les cotes inscrites ont préséance.",
        "Duplicate": "Dupliquer",
        "Duplicate order": "Dupliquer la commande",
        "Duplicate trim": "Dupliquer la moulure",
        "Enter": "Entrer",
        "Enter the actual thickness. A gauge number isn't the same thickness for every material.": "Entrez l'épaisseur réelle. Un même calibre ne donne pas la même épaisseur pour tous les matériaux.",
        "Every template is fully editable: lengths, angles and folds.": "Chaque modèle se modifie au complet : longueurs, angles et plis.",
        "Export order PDF": "Exporter la commande en PDF",
        "Extra over what's needed": "Surplus",
        "Face": "Face",
        "Face A": "Face A",
        "Face B": "Face B",
        "Finish": "Fini",
        "Finish label": "Étiquette du fini",
        "Fit": "Ajuster",
        "Folded edge — {0}": "Pli — {0}",
        "Folded length": "Longueur du pli",
        "Folds toward": "Replié vers",
        "Gauge (as your supplier lists it)": "Calibre (selon le fournisseur)",
        "General notes": "Notes générales",
        "Grade or alloy": "Nuance ou alliage",
        "Hem": "Ourlet",
        "Hem allowance (per closed hem)": "Tolérance d'ourlet (par ourlet fermé)",
        "Horizontal {0}": "Horizontal {0}",
        "Include in the PDF": "Inclure dans le PDF",
        "Included angle": "Angle intérieur",
        "Ink": "Encre",
        "Insert after": "Insérer après",
        "Insert after selected": "Insérer après la sélection",
        "Installation location": "Emplacement d'installation",
        "Installed length needed": "Longueur installée requise",
        "Joints": "Joints",
        "Joints and waste": "Joints et perte",
        "Keep end fixed": "Garder la fin fixe",
        "Keep start fixed": "Garder le début fixe",
        "Landscape": "Paysage",
        "Leave out of the PDF": "Exclure du PDF",
        "Length": "Longueur",
        "Length each": "Longueur de chacun",
        "Lengths are measured to": "Les longueurs sont mesurées",
        "Manufacturer colour code": "Code de couleur du fabricant",
        "Mark as not ordered": "Marquer comme non commandée",
        "Mark as ordered": "Marquer comme commandée",
        "Mark every trim as ordered": "Marquer toutes les moulures comme commandées",
        "Material name": "Nom du matériau",
        "Maximum piece length": "Longueur maximale de morceau",
        "Maximum stock width": "Largeur maximale du matériau",
        "Minimum flange": "Rebord minimum",
        "Mirror": "Miroir",
        "Missing: {0}": "Manquant : {0}",
        "My trim": "Ma moulure",
        "Name": "Nom",
        "Needs shop data": "Données d'atelier requises",
        "New trim order": "Nouvelle commande de moulures",
        "Not in PDF": "Pas dans le PDF",
        "Notes for this trim": "Notes pour cette moulure",
        "Only used for a flat-width estimate and checks. It's an estimate, not a verified flat pattern — your shop's numbers come first.": "Sert seulement à estimer le développé et aux vérifications. C'est une estimation, pas un développé vérifié — les données de votre atelier ont priorité.",
        "Only what's shown is rounded. Your exact numbers are kept.": "Seul l'affichage est arrondi. Vos mesures exactes sont conservées.",
        "Opening": "Ouverture",
        "Order by": "Commander par",
        "Order number": "Numéro de commande",
        "Order placed": "Commande passée",
        "Ordered": "Commandée",
        "Orders": "Commandes",
        "Orientation": "Orientation",
        "Overlaps are only taken off between pieces of the same run.": "Les chevauchements sont soustraits seulement entre les morceaux d'un même parcours.",
        "PDF language": "Langue du PDF",
        "Paper": "Papier",
        "Pieces of set lengths. Mix lengths, and split into runs.": "Des morceaux de longueurs fixes. Mélangez les longueurs et séparez en parcours.",
        "Portrait": "Portrait",
        "Preset": "Préréglage",
        "Project name": "Nom du projet",
        "Put it back": "Remettre en place",
        "Recent profiles": "Profils récents",
        "Redo": "Rétablir",
        "Remove folded edge": "Retirer le pli",
        "Remove preset": "Retirer le préréglage",
        "Remove run": "Retirer le parcours",
        "Remove this length": "Retirer cette longueur",
        "Reverse": "Inverser",
        "Revisions go up when the order changes after an export.": "La révision augmente quand la commande change après une exportation.",
        "Rotate": "Pivoter",
        "Rounding": "Arrondi",
        "Run name (optional)": "Nom du parcours (facultatif)",
        "Save": "Enregistrer",
        "Save as template": "Enregistrer comme modèle",
        "Save {0} as a preset": "Enregistrer {0} comme préréglage",
        "Saved profiles": "Profils enregistrés",
        "Section {0}": "Section {0}",
        "Select": "Sélection",
        "Settings": "Réglages",
        "Share, print or save": "Partager, imprimer ou enregistrer",
        "Sheet metal flashing: draw, dimension, order": "Solins de tôle : dessiner, coter, commander",
        "Shop data (optional)": "Données d'atelier (facultatif)",
        "Show angles": "Afficher les angles",
        "Show fractions to": "Afficher les fractions au",
        "Show overall width and height": "Afficher la largeur et la hauteur hors tout",
        "Shows what needs attention": "Montre ce qui est à vérifier",
        "Snap angles": "Aimanter les angles",
        "Snap to grid": "Aimanter à la grille",
        "Split": "Diviser",
        "Standard profiles": "Profils standards",
        "Stock piece length": "Longueur des morceaux en stock",
        "Switch": "Inverser",
        "Tap a section, bend, fold or dimension to change it. Drag a dimension to move it.": "Touchez une section, un pli, un ourlet ou une cote pour le modifier. Glissez une cote pour la déplacer.",
        "Tap or drag to add a section, then type its exact length. Drag from the first point to add at the start.": "Touchez ou glissez pour ajouter une section, puis entrez sa longueur exacte. Glissez à partir du premier point pour ajouter au début.",
        "Tap the finished side": "Touchez le côté fini",
        "Tap the side of the drawing that is finished (painted).": "Touchez le côté du dessin qui est fini (peint).",
        "Tap where the profile starts.": "Touchez où commence le profil.",
        "Texture": "Texture",
        "The installed length you need; BuildKey works out the stock pieces.": "La longueur installée requise; BuildKey calcule les morceaux en stock.",
        "The revision goes up when a trim is changed after it was exported.": "La révision augmente quand une moulure change après son exportation.",
        "This order was deleted": "Cette commande a été supprimée",
        "This trim was deleted": "Cette moulure a été supprimée",
        "Total for the PDF: {0}": "Total pour le PDF : {0}",
        "Total length": "Longueur totale",
        "Total ordered": "Total commandé",
        "Total pieces": "Nombre de morceaux",
        "Totals": "Totaux",
        "Trim": "Moulure",
        "Trim Designer": "Concepteur de moulures",
        "Trim drawing, {0} sections": "Dessin de moulure, {0} sections",
        "Trim order": "Commande de moulures",
        "Trim order {0}": "Commande de moulures {0}",
        "Trims": "Moulures",
        "Undo": "Annuler",
        "Vertical {0}": "Vertical {0}",
        "Waste allowance": "Pourcentage de perte",
        "When it changes": "Lors d'un changement",
        "Your saved trims couldn't be opened, so a copy was kept and a new list started.": "Vos moulures enregistrées n'ont pas pu être ouvertes; une copie a été gardée et une nouvelle liste a été commencée.",
        "{0} sections": "{0} sections",
        "{0} trims": "{0} moulures",
        // PDF
        "TRIM ORDER": "COMMANDE DE MOULURES",
        "TRIM INSTALLATION": "POSE DES MOULURES",
        "Drawing style": "Façon de dessiner",
        "Freehand": "Main levée",
        "Point to point": "Point par point",
        "0° (straight)": "0° (droit)",
        "Tap the side of the drawing that is finished (painted). Delete removes it.": "Touchez le côté du dessin qui est fini (peint). Supprimer l'enlève.",
        "Numbers you type are in this unit.": "Les nombres que vous tapez sont dans cette unité.",
        "Hem at the start": "Ourlet au début",
        "Hem at the end": "Ourlet à la fin",
        "Tap a section to type its length, or a corner for its angle. Drag a measurement to move it.": "Touchez une section pour taper sa longueur, ou un coin pour son angle. Glissez une cote pour la déplacer.",
        "Add a section at the end": "Ajouter une section à la fin",
        "Add a section at the start": "Ajouter une section au début",
        "Units": "Unités",
        "Draw the shape with your finger in one stroke. It's straightened for you; then tap each section to type its exact length. Start at an end of the drawing to add to it.": "Dessinez la forme d'un seul trait avec le doigt. Elle est redressée pour vous; touchez ensuite chaque section pour taper sa longueur exacte. Commencez à un bout du dessin pour l'allonger.",
        "Inches": "Pouces",
        "Fit to screen": "Ajuster à l'écran",
        "Choose the finished side": "Choisir le côté fini",
        "Millimetres": "Millimètres",
        "All bends are 90° unless marked.": "Tous les plis sont à 90° sauf indication contraire.",
        "hem": "ourlet",
        "Gauge": "Calibre",
        "Tap a gauge to fill in its thickness. Each material has its own gauge chart (nominal thicknesses); check with your supplier.": "Touchez un calibre pour remplir son épaisseur. Chaque matériau a son propre tableau de calibres (épaisseurs nominales); vérifiez avec votre fournisseur.",
        "{0} ({1} overlaps)": "{0} (chevauchements de {1})",
        "Install sheet": "Fiche de pose",
        "For the shop: nine trims per page on the order form, in portrait. Drawings are schematic. Written dimensions govern.": "Pour l'atelier : neuf moulures par page sur le bon de commande, en portrait. Les dessins sont schématiques; les cotes inscrites ont préséance.",
        "For the crew: where each trim goes, six per page. Drawings are schematic. Written dimensions govern.": "Pour l'équipe : où va chaque moulure, six par page. Les dessins sont schématiques; les cotes inscrites ont préséance.",
        "Order #": "Commande no",
        "Date": "Date",
        "Revision": "Révision",
        "Page {0} of {1}": "Page {0} de {1}",
        "Project": "Projet",
        "Jobsite": "Chantier",
        "Company": "Entreprise",
        "Supplier": "Fournisseur",
        "Contact": "Contact",
        "Notes": "Notes",
        "Trim #{0}": "Moulure #{0}",
        "Rev. {0}": "Rév. {0}",
        "Material": "Matériau",
        "Thickness": "Épaisseur",
        "gauge": "calibre",
        "Colour": "Couleur",
        "Finished side": "Côté fini",
        "{0} — dotted line on the drawing": "{0} — trait pointillé sur le dessin",
        "{0} — arrow on the drawing": "{0} — flèche sur le dessin",
        "Coating": "Revêtement",
        "Protective film": "Pellicule protectrice",
        "Yes": "Oui",
        "No": "Non",
        "Measured to": "Mesures",
        "Folded edge ({0})": "Pli ({0})",
        "opening {0}": "ouverture {0}",
        "folded toward the finished side": "replié vers le côté fini",
        "folded toward the back side": "replié vers l'endos",
        "{0} pcs × {1}": "{0} morceaux de {1}",
        "{0} pcs": "{0} morceaux",
        "Phone": "N° de téléphone",
        "Prepared by": "Préparé par",
        "Project manager": "Chargé de projet",
        "Submission date": "Date de transmission",
        "Delivery date": "Date de livraison",
        "Deliver on": "Livrer le",
        "Layout": "Présentation",
        "Order form": "Bon de commande",
        "Detailed sheets": "Fiches détaillées",
        "Nine trims per page on the order form, in portrait. Drawings are schematic. Written dimensions govern.": "Neuf moulures par page sur le bon de commande, en portrait. Les dessins sont schématiques; les cotes inscrites ont préséance.",
        "Run {0}": "Parcours {0}",
        "Quantity": "Quantité",
        "{0} pcs × {1} for {2} installed": "{0} morceaux de {1} pour {2} installés",
        "Overlap per joint": "Chevauchement par joint",
        "Installed coverage": "Couverture installée",
        "Total": "Total",
        "With {0} waste": "Avec {0} de perte",
        "Location": "Emplacement",
        "Flat width": "Développé",
        "(estimate — confirm with your shop)": "(estimation — à confirmer avec l'atelier)",
        "Material notes": "Notes sur le matériau",
        "Summary": "Sommaire",
        "Description": "Description",
        "Schematic drawing — not to scale. Do not measure from this drawing; written dimensions govern.": "Dessin schématique — pas à l'échelle. Ne pas mesurer sur le dessin; les cotes inscrites ont préséance.",
        "Made with BuildKey": "Fait avec BuildKey",
        "overall": "hors tout",
    ]
}
