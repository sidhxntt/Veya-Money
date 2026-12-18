import Foundation

/// Turns "UPI/P2M/431298/SWIGGY", "swiggy.order@icici" or "AMZN MKTP IN" into a name people recognise.
enum MerchantNames {
    private typealias Known = (key: String, name: String, category: Category)

    // MARK: Known merchants
    // Each entry is how the merchant is written in alerts, squashed to lowercase letters and digits, and the name
    // to show. Spellings of one merchant share a name ("bescom", "bangaloreelectricity"), which is how
    // `sameMerchant` links a bill to its payment. A key matches whole words only ("ola" in "OLA CABS", never in
    // "Coca Cola"); several words can make one key ("airindia" is "Air India" or "AIRINDIA").

    private static let food: [(String, String)] = [
        ("swiggy", "Swiggy"), ("swiggydineout", "Swiggy Dineout"), ("zomato", "Zomato"), ("eatsure", "EatSure"),
        ("eatclub", "EatClub"), ("box8", "Box8"), ("faasos", "Faasos"), ("rebelfoods", "Rebel Foods"),
        ("behrouz", "Behrouz Biryani"), ("behrouzbiryani", "Behrouz Biryani"), ("ovenstory", "Oven Story"),
        ("zeptocafe", "Zepto Cafe"), ("freshmenu", "FreshMenu"),
        ("starbucks", "Starbucks"), ("tatastarbucks", "Starbucks"), ("thirdwave", "Third Wave Coffee"),
        ("thirdwavecoffee", "Third Wave Coffee"), ("chaipoint", "Chai Point"), ("bluetokai", "Blue Tokai"),
        ("barista", "Barista"), ("costa", "Costa Coffee"), ("costacoffee", "Costa Coffee"),
        ("cafecoffeeday", "Café Coffee Day"), ("coffeeday", "Café Coffee Day"), ("ccd", "Café Coffee Day"),
        ("chaayos", "Chaayos"),
        ("dominos", "Domino's"), ("jubilantfoodworks", "Domino's"), ("mcdonald", "McDonald's"),
        ("mcdonalds", "McDonald's"), ("hardcastle", "McDonald's"), ("kfc", "KFC"), ("burgerking", "Burger King"),
        ("pizzahut", "Pizza Hut"), ("subway", "Subway"), ("tacobell", "Taco Bell"), ("dunkin", "Dunkin'"),
        ("krispykreme", "Krispy Kreme"), ("theobroma", "Theobroma"), ("wowmomo", "Wow! Momo"),
        ("baskinrobbins", "Baskin Robbins"), ("naturalsicecream", "Naturals Ice Cream"),
        ("haldiram", "Haldiram's"), ("haldirams", "Haldiram's"), ("barbeque", "Barbeque Nation"),
        ("barbequenation", "Barbeque Nation"), ("mainlandchina", "Mainland China"), ("biryanibykilo", "Biryani By Kilo"),
        ("meghanafoods", "Meghana Foods"), ("a2b", "A2B"), ("adyaranandabhavan", "A2B"),
        ("saravanabhavan", "Saravana Bhavan"), ("indigodeli", "The Indigo Deli"),
    ]

    private static let drinks: [(String, String)] = [
        ("toit", "Toit"), ("arborbrewing", "Arbor Brewing Company"),
    ]

    private static let groceries: [(String, String)] = [
        ("swiggyinstamart", "Swiggy Instamart"), ("instamart", "Swiggy Instamart"),
        ("zepto", "Zepto"), ("blinkit", "Blinkit"), ("grofers", "Blinkit"),
        ("bigbasket", "Big Basket"), ("bbnow", "Big Basket"), ("bbdaily", "Big Basket"),
        ("supermarketgrocerysupplies", "Big Basket"), ("dmart", "DMart"), ("avenuesupermarts", "DMart"),
        ("jiomart", "JioMart"), ("licious", "Licious"), ("freshtohome", "FreshToHome"), ("dunzo", "Dunzo"),
        ("countrydelight", "Country Delight"), ("milkbasket", "Milkbasket"), ("naturesbasket", "Nature's Basket"),
        ("moreretail", "More Supermarket"), ("moresupermarket", "More Supermarket"), ("spencers", "Spencer's"), ("starbazaar", "Star Bazaar"),
        ("reliancefresh", "Reliance Fresh"), ("reliancesmart", "Reliance Smart"), ("smartbazaar", "Smart Bazaar"),
        ("metrocashandcarry", "Metro Cash & Carry"), ("metrocashcarry", "Metro Cash & Carry"),
        ("metrowholesale", "Metro Cash & Carry"), ("ratnadeep", "Ratnadeep"), ("luluhypermarket", "Lulu Hypermarket"),
        ("spar", "SPAR"),
    ]

    private static let travel: [(String, String)] = [
        ("uber", "Uber"), ("ola", "Ola"), ("olacabs", "Ola"), ("anitechnologies", "Ola"), ("rapido", "Rapido"),
        ("roppentransportation", "Rapido"), ("blusmart", "BluSmart"), ("nammayatri", "Namma Yatri"), ("yulu", "Yulu"),
        ("zoomcar", "Zoomcar"),
        ("irctc", "IRCTC"), ("indianrailways", "IRCTC"), ("makemytrip", "MakeMyTrip"), ("goibibo", "Goibibo"),
        ("yatra", "Yatra"), ("cleartrip", "Cleartrip"), ("ixigo", "ixigo"), ("easemytrip", "EaseMyTrip"),
        ("redbus", "redBus"), ("abhibus", "AbhiBus"),
        ("indigo", "IndiGo"), ("goindigo", "IndiGo"), ("interglobe", "IndiGo"), ("airindia", "Air India"),
        ("airindiaexpress", "Air India Express"), ("vistara", "Vistara"), ("spicejet", "SpiceJet"),
        ("akasa", "Akasa Air"), ("akasaair", "Akasa Air"),
        ("metro", "Metro"), ("nammametro", "Namma Metro"), ("bmrcl", "Namma Metro"), ("delhimetro", "Delhi Metro"),
        ("dmrc", "Delhi Metro"), ("mumbaimetro", "Mumbai Metro"), ("bmtc", "BMTC"), ("ksrtc", "KSRTC"),
        ("msrtc", "MSRTC"), ("tsrtc", "TSRTC"), ("apsrtc", "APSRTC"), ("fastag", "FASTag"),
    ]

    private static let fuel: [(String, String)] = [
        ("shell", "Shell"), ("hpcl", "HP Petrol"), ("hppetrol", "HP Petrol"), ("hindustanpetroleum", "HP Petrol"), ("iocl", "Indian Oil"),
        ("indianoil", "Indian Oil"), ("bpcl", "BPCL"), ("bharatpetroleum", "BPCL"), ("nayara", "Nayara"),
        ("nayaraenergy", "Nayara"), ("jiobp", "Jio-bp"), ("reliancebp", "Jio-bp"),
    ]

    private static let stay: [(String, String)] = [
        ("oyo", "OYO"), ("oyorooms", "OYO"), ("airbnb", "Airbnb"), ("treebo", "Treebo"), ("fabhotels", "FabHotels"),
        ("zostel", "Zostel"), ("agoda", "Agoda"), ("bookingcom", "Booking.com"), ("tajhotels", "Taj Hotels"),
        ("marriott", "Marriott"), ("lemontree", "Lemon Tree Hotels"), ("hotelindigo", "Hotel Indigo"),
    ]

    private static let bills: [(String, String)] = [
        ("bescom", "BESCOM"), ("bangaloreelectricity", "BESCOM"), ("bengaluruelectricity", "BESCOM"),
        ("msedcl", "MSEDCL"), ("mahavitaran", "MSEDCL"), ("mahadiscom", "MSEDCL"),
        ("maharashtrastateelectricity", "MSEDCL"), ("tatapower", "Tata Power"), ("adanielectricity", "Adani Electricity"),
        ("aeml", "Adani Electricity"), ("tneb", "TNEB"), ("tangedco", "TNEB"), ("tnpdcl", "TNEB"),
        ("bses", "BSES"), ("bsesrajdhani", "BSES"), ("bsesyamuna", "BSES"), ("torrentpower", "Torrent Power"),
        ("cesc", "CESC"), ("kseb", "KSEB"), ("tsspdcl", "TSSPDCL"), ("uppcl", "UPPCL"), ("bwssb", "BWSSB"),
        ("mahanagargas", "Mahanagar Gas"), ("mgl", "Mahanagar Gas"), ("indraprasthagas", "Indraprastha Gas"),
        ("igl", "Indraprastha Gas"), ("adanigas", "Adani Gas"), ("gujaratgas", "Gujarat Gas"),
        ("airtel", "Airtel"), ("bhartiairtel", "Airtel"), ("airtelxstream", "Airtel"),
        ("jio", "Jio"), ("reliancejio", "Jio"), ("jioinfocomm", "Jio"), ("reliancejioinfocomm", "Jio"),
        ("jiofiber", "Jio"), ("vi", "Vi"), ("vodafoneidea", "Vi"), ("vodafone", "Vi"), ("vipostpaid", "Vi"), ("viprepaid", "Vi"),
        ("bsnl", "BSNL"), ("mtnl", "MTNL"), ("actfibernet", "ACT Fibernet"), ("atriaconvergence", "ACT Fibernet"),
        ("hathway", "Hathway"), ("excitel", "Excitel"), ("tataplay", "Tata Play"), ("tatasky", "Tata Play"),
        ("dishtv", "Dish TV"), ("d2h", "d2h"), ("videocond2h", "d2h"), ("sundirect", "Sun Direct"),
        ("lic", "LIC"), ("licofindia", "LIC"), ("lifeinsurancecorporation", "LIC"),
        ("lichousingfinance", "LIC Housing Finance"),
    ]

    private static let shopping: [(String, String)] = [
        ("amazon", "Amazon"), ("amzn", "Amazon"), ("amazonpay", "Amazon"), ("flipkart", "Flipkart"),
        ("myntra", "Myntra"), ("ajio", "AJIO"), ("nykaa", "Nykaa"), ("croma", "Croma"), ("decathlon", "Decathlon"),
        ("tatacliq", "Tata CLiQ"), ("meesho", "Meesho"), ("lenskart", "Lenskart"), ("snapdeal", "Snapdeal"),
        ("shopsy", "Shopsy"), ("firstcry", "FirstCry"), ("purplle", "Purplle"), ("mamaearth", "Mamaearth"),
        ("reliancedigital", "Reliance Digital"), ("reliancetrends", "Reliance Trends"), ("vijaysales", "Vijay Sales"),
        ("lifestyle", "Lifestyle"), ("westside", "Westside"), ("hm", "H&M"), ("hennesmauritz", "H&M"),
        ("zara", "Zara"), ("uniqlo", "Uniqlo"), ("pantaloons", "Pantaloons"), ("maxfashion", "Max Fashion"),
        ("maxretail", "Max Fashion"), ("shoppersstop", "Shoppers Stop"), ("bata", "Bata"), ("puma", "Puma"),
        ("nike", "Nike"), ("adidas", "Adidas"), ("levis", "Levi's"), ("ikea", "IKEA"), ("pepperfry", "Pepperfry"),
        ("urbanladder", "Urban Ladder"), ("metroshoes", "Metro Shoes"), ("indigopaints", "Indigo Paints"),
        ("asianpaints", "Asian Paints"), ("apollotyres", "Apollo Tyres"),
    ]

    private static let fun: [(String, String)] = [
        ("netflix", "Netflix"), ("spotify", "Spotify"), ("amazonprime", "Amazon Prime"), ("primevideo", "Prime Video"),
        ("youtube", "YouTube"), ("youtubepremium", "YouTube Premium"), ("hotstar", "Disney+ Hotstar"),
        ("disneyhotstar", "Disney+ Hotstar"), ("jiohotstar", "JioHotstar"), ("jiocinema", "JioCinema"),
        ("sonyliv", "SonyLIV"), ("zee5", "ZEE5"), ("jiosaavn", "JioSaavn"), ("gaana", "Gaana"), ("audible", "Audible"),
        ("googleplay", "Google Play"), ("googleone", "Google One"), ("applecom", "Apple Services"),
        ("applecombill", "Apple Services"), ("appleservices", "Apple Services"), ("itunes", "Apple Services"), ("steam", "Steam"),
        ("steampowered", "Steam"), ("playstation", "PlayStation"), ("xbox", "Xbox"), ("epicgames", "Epic Games"),
        ("dream11", "Dream11"), ("bookmyshow", "BookMyShow"), ("bigtreeentertainment", "BookMyShow"),
        ("pvr", "PVR Cinemas"), ("pvrcinemas", "PVR Cinemas"), ("pvrinox", "PVR INOX"), ("inox", "INOX"),
        ("inoxleisure", "INOX"), ("cinepolis", "Cinépolis"), ("wonderla", "Wonderla"),
    ]

    private static let health: [(String, String)] = [
        ("apollo", "Apollo Pharmacy"), ("apollopharmacy", "Apollo Pharmacy"), ("apollo247", "Apollo 24|7"),
        ("apollohospital", "Apollo Hospitals"), ("apollohospitals", "Apollo Hospitals"), ("pharmeasy", "PharmEasy"),
        ("1mg", "Tata 1mg"), ("tata1mg", "Tata 1mg"), ("netmeds", "Netmeds"), ("medplus", "MedPlus"),
        ("truemeds", "Truemeds"), ("wellnessforever", "Wellness Forever"), ("practo", "Practo"),
        ("cultfit", "Cult.fit"), ("curefit", "Cult.fit"), ("healthifyme", "HealthifyMe"),
        ("metropolis", "Metropolis Labs"), ("thyrocare", "Thyrocare"), ("lalpathlabs", "Dr Lal PathLabs"),
        ("drlalpathlabs", "Dr Lal PathLabs"), ("orangehealth", "Orange Health"), ("redcliffelabs", "Redcliffe Labs"),
        ("fortis", "Fortis"), ("manipalhospitals", "Manipal Hospitals"), ("maxhealthcare", "Max Healthcare"),
    ]

    private static let gifts: [(String, String)] = [
        ("archies", "Archies"), ("fnp", "Ferns N Petals"), ("fernsnpetals", "Ferns N Petals"), ("igp", "IGP"),
    ]

    /// Known, but with no category of their own.
    private static let others: [(String, String)] = [
        ("urbancompany", "Urban Company"), ("urbanclap", "Urban Company"),
    ]

    /// Every known merchant, longest key first, so "Swiggy Instamart" wins over "Swiggy" and
    /// "Metro Cash and Carry" over "Metro".
    private static let known: [Known] = {
        let groups: [(Category, [(String, String)])] = [
            (.food, food), (.drinks, drinks), (.groceries, groceries), (.travel, travel), (.fuel, fuel),
            (.stay, stay), (.bills, bills), (.shopping, shopping), (.fun, fun), (.health, health), (.gifts, gifts),
            (.other, others),
        ]
        let all: [Known] = groups.flatMap { category, pairs in pairs.map { (key: $0.0, name: $0.1, category: category) } }
        return all.sorted { $0.key.count != $1.key.count ? $0.key.count > $1.key.count : $0.key < $1.key }
    }()

    // MARK: Words that aren't the merchant

    /// Payment gateways that put their own name before the shop's: "RZP*FOO", "PAYU FOO".
    private static let gateways: [String: String] = [
        "razorpay": "Razorpay", "rzp": "Razorpay", "payu": "PayU", "pyu": "PayU", "payubiz": "PayU",
        "billdesk": "BillDesk", "ccavenue": "CCAvenue", "cashfree": "Cashfree", "easebuzz": "Easebuzz",
        "instamojo": "Instamojo", "juspay": "Juspay", "paypal": "PayPal",
    ]

    /// Names that are a gateway only before a "*" ("PAYTM*UBER", "GOOGLE*YOUTUBE"); "Google Cloud" is a real name.
    private static let starGateways: [String: String] = gateways.merging(
        ["paytm": "Paytm", "google": "Google", "phonepe": "PhonePe", "pp": "PayPal"]) { first, _ in first }

    /// What a gateway's own company name adds: "RAZORPAY SOFTWARE" names no shop.
    private static let gatewayFiller: Set<String> = [
        "software", "payments", "payment", "technologies", "solutions", "services", "india", "in", "online",
    ]

    /// Company words dropped from the end of a name: "Acme Payments Pvt Ltd" is "Acme".
    private static let companyTails: Set<String> = [
        "pvt", "private", "ltd", "limited", "pvtltd", "llp", "inc", "payments",
    ]

    /// Cities a card writes after the shop: "SWIGGY*BANGALORE", "ACME CAFE MUMBAI IN".
    private static let cities: Set<String> = [
        "bangalore", "bengaluru", "blr", "mumbai", "bombay", "delhi", "newdelhi", "gurgaon", "gurugram", "noida",
        "hyderabad", "chennai", "pune", "kolkata", "ahmedabad", "jaipur", "kochi", "mysore", "chandigarh", "lucknow",
    ]

    /// What may follow a known name glued into one word: "UBERINDIA", "AMAZONPAYINDIA", "AIRTELPOSTPAID".
    private static let gluedTails: Set<String> = cities.union([
        "india", "in", "ind", "pvt", "private", "ltd", "limited", "llp", "inc", "com", "co", "online", "app",
        "payments", "payment", "retail", "store", "stores", "order", "orders", "services", "technologies", "tech",
        "solutions", "marketplace", "mktp", "bill", "bills", "recharge", "postpaid", "prepaid", "broadband",
    ])

    /// Words in a bill or payment name that don't tell merchants apart: "BESCOM bill", "Jio prepaid recharge".
    private static let filler: Set<String> = [
        "pvt", "private", "ltd", "limited", "llp", "inc", "the", "payment", "payments", "bill", "bills", "emi",
        "recharge", "postpaid", "prepaid", "subscription", "autopay", "mandate", "nach", "monthly", "plan",
    ]

    /// Pieces of a "UPI/P2M/431298/SWIGGY" string that aren't a name.
    private static let upiCodes: Set<String> = [
        "upi", "p2m", "p2a", "imps", "neft", "rtgs", "pos", "ecom", "dr", "cr", "payment", "pay", "paid", "na",
        "null", "ref", "txn", "collect",
        "sbin", "hdfc", "icic", "utib", "yesb", "kkbk", "punb", "barb", "cnrb", "ubin", "idib", "indb", "ibkl",
        "fdrl", "airp", "pytm", "jiop", "idfb", "aubl", "cbin", "iobe", "maha", "ucba", "kvbl", "sibl", "rbl",
    ]

    /// Common last words of shop names, to finish one the SMS cut short ("BOMBAY BIRYA").
    private static let shopWords: [String] = [
        "biryani", "restaurant", "enterprises", "traders", "trading", "supermarket", "hypermarket", "pharmacy",
        "medicals", "chemists", "druggists", "sweets", "bakery", "provisions", "general", "electronics",
        "electricals", "hospital", "diagnostics", "clinic", "fashions", "garments", "textiles", "jewellers",
        "collections", "departmental", "stationery", "hardware", "automobiles", "caterers", "kitchen", "beverages",
    ]

    /// Short words left lowercase inside a name: "Metro Cash and Carry".
    private static let smallWords: Set<String> = ["and", "of", "the", "for", "by"]

    /// Short words without vowels that aren't acronyms: "Dr", "Mr", "Rd".
    private static let shortWords: Set<String> = ["mr", "dr", "st", "jr", "sr", "ms", "mrs", "rd", "nr"]

    // MARK: Matching

    /// Lowercase letters and digits only, for matching.
    static func key(_ text: String) -> String {
        text.lowercased().filter { $0.isLetter || $0.isNumber }
    }

    /// Lowercase words with accents and apostrophes taken out: "Haldiram's Café" → ["haldirams", "cafe"].
    private static func words(_ text: String) -> [String] {
        text.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: nil)
            .replacingOccurrences(of: "['’]", with: "", options: .regularExpression)
            .split { !$0.isLetter && !$0.isNumber }
            .map(String.init)
    }

    /// Whether `key` is one or more whole words in a row: "airindia" in ["air", "india"], "ola" in ["ola", "cabs"],
    /// but not in ["coca", "cola"] or ["motorola"].
    private static func isRun(_ key: String, in words: [String]) -> Bool {
        for start in words.indices {
            var run = ""
            for word in words[start...] {
                run += word
                if run == key { return true }
                if run.count >= key.count || !key.hasPrefix(run) { break }
            }
        }
        return false
    }

    /// Whether text after a known name is only country, company or city words: "india" in "uberindia".
    private static func isGluedTail(_ rest: Substring) -> Bool {
        rest.isEmpty || gluedTails.contains { rest.hasPrefix($0) && isGluedTail(rest.dropFirst($0.count)) }
    }

    /// Whether a known key is in these words: as whole words, glued to a country or company word ("UBERINDIA"),
    /// after a gateway ("PAYTMUBER"), or at the start of one long word when the key is long ("BOOKMYSHOWLIVE").
    /// `glued` is each word, plus each word with a gateway taken off its front.
    private static func matches(_ key: String, _ words: [String], glued: [String]) -> Bool {
        if isRun(key, in: words) { return true }
        return glued.contains { word in
            key.count >= 3 && word.hasPrefix(key) && (key.count >= 7 || isGluedTail(word.dropFirst(key.count)))
        }
    }

    /// The known merchant in some text, if any.
    private static func lookup(_ text: String) -> Known? {
        let found = words(text)
        guard !found.isEmpty else { return nil }
        let glued = found.flatMap { word in
            [word] + starGateways.keys.compactMap { word.hasPrefix($0) ? String(word.dropFirst($0.count)) : nil }
        }
        return known.first { matches($0.key, found, glued: glued) }
    }

    // MARK: Cleaning

    static func clean(_ raw: String) -> String {
        var text = mainPiece(raw.trimmingCharacters(in: .whitespacesAndNewlines))
        // A UPI ID: only the part before "@" names anyone ("rahul@jio" isn't a Jio bill).
        if let at = text.firstIndex(of: "@") {
            let handle = String(text[..<at])
            if let digits = firstMatch(#"^\+?(\d{4,})(?:[._\-].*)?$"#, in: handle) { return "UPI ••\(digits.suffix(4))" }
            text = handle
        } else if let digits = firstMatch(#"^(?:\+?91[\s\-]?)?([6-9]\d{9})$"#, in: text) {
            return "UPI ••\(digits.suffix(4))"
        }
        if let match = lookup(text) { return match.name }
        return shopName(text)
    }

    /// The name-like piece of "UPI/P2M/431298/SWIGGY" or "UPI-SWIGGY-431298": a name before a UPI ID, and
    /// never a bank code, IFSC or reference number.
    private static func mainPiece(_ text: String) -> String {
        let separator: Character
        if text.contains("/") { separator = "/" } else if text.uppercased().hasPrefix("UPI-") { separator = "-" } else { return text }
        let named = text.split(separator: separator)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { piece in
                piece.rangeOfCharacter(from: .letters) != nil && !upiCodes.contains(piece.lowercased())
                    && firstMatch(#"^([A-Za-z]{4}0[A-Za-z0-9]{6})$"#, in: piece) == nil
            }
        let plain = named.filter { !$0.contains("@") }
        return plain.max { $0.count < $1.count } ?? named.max { $0.count < $1.count } ?? text
    }

    /// A name we don't know, tidied: the gateway, a card's city and country, company words and numbers taken out,
    /// then written in title case.
    private static func shopName(_ text: String) -> String {
        var text = text
        var gateway: String?
        // "RZP*FOO", "BILLDESK*BESCOM", "SWIGGY*BANGALORE": a gateway before the "*" goes, and so does a city
        // or order code after the shop.
        if text.contains("*") {
            let parts = text.split(separator: "*").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
            gateway = parts.map { key($0) }.first { starGateways[$0] != nil }
            text = parts.first { starGateways[key($0)] == nil } ?? ""
        }
        var words = text
            .replacingOccurrences(of: #"[._\-*,()]+"#, with: " ", options: .regularExpression)
            .split(separator: " ")
            .map(String.init)
        // "PAYU FOO": a gateway named before the shop.
        while let first = words.first, gateways[key(first)] != nil {
            gateway = gateway ?? key(first)
            words.removeFirst()
        }
        words.removeAll { $0.allSatisfy(\.isNumber) || key($0) == "mktp" }
        // "ACME CAFE MUMBAI IN": a card's city and country code.
        if words.count > 2, key(words[words.count - 1]) == "in", cities.contains(key(words[words.count - 2])) {
            words.removeLast(2)
        }
        while words.count > 1, let last = words.last, companyTails.contains(key(last)) { words.removeLast() }
        // Only the gateway's own company name ("RAZORPAY SOFTWARE"): no shop to show, so name the gateway.
        if let gateway, words.allSatisfy({ gatewayFiller.contains(key($0)) || companyTails.contains(key($0)) }) {
            return starGateways[gateway] ?? "Payment"
        }
        let name = titled(words)
        return name.isEmpty ? "UPI payment" : name
    }

    /// "BOMBAY BIRYA" → "Bombay Biryani", "SHELLY'S BAKERY" → "Shelly's Bakery", "KFC" stays "KFC".
    private static func titled(_ words: [String]) -> String {
        var out = words.enumerated().map { titleWord($1, first: $0 == 0) }
        // A last word the SMS cut short, when only one common shop word starts with it.
        if out.count >= 2, let last = out.last?.lowercased(), last.count >= 5, last.allSatisfy(\.isLetter) {
            let fits = shopWords.filter { $0.hasPrefix(last) && $0.count >= last.count + 2 }
            if fits.count == 1, let full = fits.first { out[out.count - 1] = full.prefix(1).uppercased() + full.dropFirst() }
        }
        return out.joined(separator: " ")
    }

    private static func titleWord(_ word: String, first: Bool) -> String {
        // Already written with care: "McDonald's", "iStore".
        if word.dropFirst().contains(where: \.isUppercase), word.contains(where: \.isLowercase) { return word }
        let lower = word.lowercased()
        if !first, smallWords.contains(lower) { return lower }
        if word.contains("&"), word.count <= 5 { return word.uppercased() }
        let vowels = lower.contains { "aeiou".contains($0) }
        if lower.count <= 4, lower.allSatisfy(\.isLetter), !vowels, !shortWords.contains(lower) { return word.uppercased() }
        return lower.prefix(1).uppercased() + lower.dropFirst()
    }

    /// The first capture group of a pattern, if it matches.
    private static func firstMatch(_ pattern: String, in text: String) -> String? {
        guard let regex = try? NSRegularExpression(pattern: pattern),
              let match = regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)),
              match.numberOfRanges > 1, let range = Range(match.range(at: 1), in: text) else { return nil }
        return String(text[range])
    }

    // MARK: Comparing

    /// Whether two names are the same merchant or payee: a bill or EMI you set up ("Bangalore Electricity")
    /// and the name a bank wrote for its payment ("BESCOM"). Known merchants match by their other names
    /// ("Mahavitaran" is MSEDCL, "Bharti Airtel" is Airtel); otherwise one name must be whole words of the other,
    /// so a "Jio" bill never matches a "JioMart" order.
    static func sameMerchant(_ a: String, _ b: String) -> Bool {
        if let x = lookup(a), let y = lookup(b), x.name == y.name { return true }
        let x = words(a).filter { !filler.contains($0) }, y = words(b).filter { !filler.contains($0) }
        let xKey = x.joined(), yKey = y.joined()
        guard xKey.count >= 3, yKey.count >= 3 else { return false }
        return isRun(xKey, in: y) || isRun(yKey, in: x)
    }

    /// Whether a rule's text ("ola", "Swiggy", "air india") matches a payment's name: whole words, in order, any
    /// case. "ola" matches "Ola Cabs" but not "Coca Cola" or "Motorola"; "domino" matches "Domino's".
    static func ruleMatches(_ match: String, _ name: String) -> Bool {
        let rule = words(match).joined()
        guard !rule.isEmpty else { return false }
        let named = words(name)
        return isRun(rule, in: named) || isRun(rule + "s", in: named)
    }

    /// The gateway, when a cleaned-up name is only a payment gateway's ("Razorpay", "BillDesk", "PayU"): no shop
    /// is named (`PayeeKey`, row H6).
    static func gatewayOnly(_ name: String) -> String? {
        let named = key(name)
        return Set(gateways.values).first { key($0) == named }
    }

    /// A best guess at the category for a cleaned-up name, if it's a merchant we know.
    static func category(for name: String) -> Category? {
        guard let match = lookup(name), match.category != .other else { return nil }
        return match.category
    }
}
