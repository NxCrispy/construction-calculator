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
        // PDF
        "TRIM ORDER": "COMMANDE DE MOULURES",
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
