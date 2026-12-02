import Testing
@testable import VeyaMoney

/// Merchant and payee names as banks write them. One test per checklist case (`checklist.md` at the repo root).
struct MerchantNamesTests {
    /// Names that already read well must keep doing so.
    @Test func g1ExistingNames() {
        #expect(MerchantNames.clean("Swiggy") == "Swiggy")
        #expect(MerchantNames.clean("UPI/P2M/431298/SWIGGY") == "Swiggy")
        #expect(MerchantNames.clean("UPI-SWIGGY-431298") == "Swiggy")
        #expect(MerchantNames.clean("swiggy.order@icici") == "Swiggy")
        #expect(MerchantNames.clean("swiggy@icici") == "Swiggy")
        #expect(MerchantNames.clean("AMZN MKTP IN") == "Amazon")
        #expect(MerchantNames.clean("rahul.kumar@okaxis") == "Rahul Kumar")
        #expect(MerchantNames.clean("RAHUL KUMAR") == "Rahul Kumar")
        #expect(MerchantNames.clean("UPI/P2A/431298/RAHUL KUMAR/9876543210@ybl") == "Rahul Kumar")
        #expect(MerchantNames.clean("UPI/P2M/431298/swiggy@yesbank/YESB") == "Swiggy")
        #expect(MerchantNames.clean("OLA CABS") == "Ola")
        #expect(MerchantNames.clean("rahul@jio") == "Rahul")
    }

    @Test func g5PaymentGateways() {
        #expect(MerchantNames.clean("RZP*FOO") == "Foo")
        #expect(MerchantNames.clean("PYU*FOO") == "Foo")
        #expect(MerchantNames.clean("RAZORPAY*THE BEAR HOUSE") == "The Bear House")
        #expect(MerchantNames.clean("BILLDESK*BESCOM") == "BESCOM")
        #expect(MerchantNames.clean("CCAVENUE*X") == "X")
        #expect(MerchantNames.clean("PAYU FOO MART") == "Foo Mart")
        #expect(MerchantNames.clean("payu.acmestore@hdfcbank") == "Acmestore")
        // Only the gateway's own name: there's no shop to show, so the gateway is named.
        #expect(MerchantNames.clean("RAZORPAY*SOFTWARE") == "Razorpay")
        #expect(MerchantNames.clean("RAZORPAY SOFTWARE PVT LTD") == "Razorpay")
        #expect(MerchantNames.clean("PAYU") == "PayU")
        #expect(MerchantNames.category(for: MerchantNames.clean("BILLDESK*BESCOM")) == .bills)
    }

    @Test func g6CleaningKeepsRealWords() {
        #expect(MerchantNames.clean("Air India") == "Air India")
        #expect(MerchantNames.clean("AIR INDIA LIMITED") == "Air India")
        #expect(MerchantNames.category(for: "Air India") == .travel)
        #expect(MerchantNames.clean("ROYAL INDIA RESTAURANT") == "Royal India Restaurant")
        #expect(MerchantNames.clean("WALK IN CLINIC") == "Walk In Clinic")
        #expect(MerchantNames.clean("INDIAN COFFEE HOUSE") == "Indian Coffee House")
        #expect(MerchantNames.clean("ACME PAYMENTS PVT LTD") == "Acme")
        #expect(MerchantNames.clean("Sharma Enterprises Private Limited") == "Sharma Enterprises")
        #expect(MerchantNames.clean("ACME CAFE MUMBAI IN") == "Acme Cafe")
    }

    @Test func g7KnownMerchantsMatchWholeWords() {
        #expect(MerchantNames.clean("SHELLY'S BAKERY") == "Shelly's Bakery")
        #expect(MerchantNames.category(for: "Shelly's Bakery") == nil)
        #expect(MerchantNames.clean("SHELL INDIA MARKETS") == "Shell")
        #expect(MerchantNames.clean("METRO CASH AND CARRY") == "Metro Cash & Carry")
        #expect(MerchantNames.category(for: "Metro Cash & Carry") == .groceries)
        #expect(MerchantNames.clean("METROPOLIS LABS") == "Metropolis Labs")
        #expect(MerchantNames.category(for: "Metropolis Healthcare") == .health)
        #expect(MerchantNames.clean("INDIGO PAINTS") == "Indigo Paints")
        #expect(MerchantNames.category(for: "Indigo Paints") != .travel)
        #expect(MerchantNames.clean("INDIGO") == "IndiGo")
        #expect(MerchantNames.category(for: "Coca Cola") == nil)
        #expect(MerchantNames.category(for: "Motorola") == nil)
        #expect(MerchantNames.clean("JIOMART") == "JioMart")
    }

    @Test func g8GluedNames() {
        #expect(MerchantNames.clean("UBERINDIA") == "Uber")
        #expect(MerchantNames.clean("SWIGGYINSTAMART") == "Swiggy Instamart")
        #expect(MerchantNames.clean("AMAZONPAYINDIA") == "Amazon")
        #expect(MerchantNames.clean("AIRTELPOSTPAID") == "Airtel")
        #expect(MerchantNames.clean("NETFLIX.COM") == "Netflix")
        #expect(MerchantNames.category(for: "UBERINDIA") == .travel)
    }

    @Test func g9CardNetworkNames() {
        #expect(MerchantNames.clean("SWIGGY*BANGALORE") == "Swiggy")
        #expect(MerchantNames.clean("PAYTM*UBER") == "Uber")
        #expect(MerchantNames.clean("PAYTMUBER") == "Uber")
        #expect(MerchantNames.clean("BOMBAY CAFE*BANGALORE") == "Bombay Cafe")
        #expect(MerchantNames.clean("GOOGLE*YOUTUBE PREMIUM") == "YouTube Premium")
        #expect(MerchantNames.clean("GOOGLE CLOUD") == "Google Cloud")
    }

    @Test func g10NamesCutShort() {
        #expect(MerchantNames.clean("BOMBAY BIRYA") == "Bombay Biryani")
        #expect(MerchantNames.clean("SRI KRISHNA SWEE") == "Sri Krishna Swee")
        #expect(MerchantNames.clean("NEW LAKSHMI SUPERMARK") == "New Lakshmi Supermarket")
        #expect(MerchantNames.clean("KUMAR TRADE") == "Kumar Traders")
        // Two words fit ("Electronics", "Electricals"), so it's left as written.
        #expect(MerchantNames.clean("RAJ ELECTR") == "Raj Electr")
        #expect(MerchantNames.clean("BBQ HUT") == "BBQ Hut")
        #expect(MerchantNames.clean("DR SHARMA CLINIC") == "Dr Sharma Clinic")
    }

    @Test func g11PhoneNumberUPI() {
        #expect(MerchantNames.clean("9876543210@ybl") == "UPI ••3210")
        #expect(MerchantNames.clean("919876543210@paytm") == "UPI ••3210")
        #expect(MerchantNames.clean("9876543210-2@ybl") == "UPI ••3210")
        #expect(MerchantNames.clean("UPI/P2A/431298/9876543210@ybl") == "UPI ••3210")
        #expect(MerchantNames.clean("9876543210") == "UPI ••3210")
        #expect(MerchantNames.clean("9123456789@okaxis") != MerchantNames.clean("9876543210@okaxis"))
    }

    @Test func g13KnownMerchants() {
        let expected: [(String, Category)] = [
            ("AMAZON PRIME", .fun), ("Netflix", .fun), ("PRIMEVIDEO", .fun), ("YouTube Premium", .fun),
            ("AMAZON", .shopping), ("Zepto Cafe", .food), ("LICIOUS", .groceries), ("LENSKART", .shopping),
            ("TATA CLIQ", .shopping), ("MEESHO", .shopping), ("DUNZO", .groceries), ("BIGBASKET", .groceries),
            ("RELIANCE DIGITAL", .shopping), ("RELIANCE TRENDS", .shopping), ("RELIANCE SMART", .groceries),
            ("LIFESTYLE", .shopping), ("WESTSIDE", .shopping), ("H&M", .shopping), ("ZARA", .shopping),
            ("UNIQLO", .shopping), ("PANTALOONS", .shopping), ("MAX FASHION", .shopping), ("STARBUCKS", .food),
            ("KFC", .food), ("BURGER KING", .food), ("PIZZA HUT", .food), ("SUBWAY", .food), ("Haldiram's", .food),
            ("BARISTA", .food), ("COSTA COFFEE", .food), ("Café Coffee Day", .food), ("CHAAYOS", .food),
            ("BOX8", .food), ("FAASOS", .food), ("REBEL FOODS", .food), ("EATCLUB", .food), ("BEHROUZ", .food),
            ("OLA", .travel), ("UBER", .travel), ("RAPIDO", .travel), ("BLUSMART", .travel), ("NAMMA YATRI", .travel),
            ("IRCTC", .travel), ("YATRA", .travel), ("CLEARTRIP", .travel), ("GOIBIBO", .travel), ("IXIGO", .travel),
            ("VISTARA", .travel), ("SPICEJET", .travel), ("AKASA AIR", .travel), ("ABHIBUS", .travel),
            ("ZOOMCAR", .travel), ("HPCL", .fuel), ("BPCL", .fuel), ("IOCL", .fuel), ("SHELL", .fuel),
            ("NAYARA ENERGY", .fuel), ("JIO-BP", .fuel), ("BESCOM", .bills), ("MSEDCL", .bills), ("TATA POWER", .bills),
            ("ADANI ELECTRICITY", .bills), ("TANGEDCO", .bills), ("TNEB", .bills), ("BSES RAJDHANI", .bills),
            ("TORRENT POWER", .bills), ("MAHANAGAR GAS", .bills), ("INDRAPRASTHA GAS", .bills), ("AIRTEL", .bills),
            ("JIO", .bills), ("VODAFONE IDEA", .bills), ("BSNL", .bills), ("ACT FIBERNET", .bills),
            ("HATHWAY", .bills), ("TATA PLAY", .bills), ("DISH TV", .bills), ("APOLLO PHARMACY", .health),
            ("PHARMEASY", .health), ("TATA 1MG", .health), ("NETMEDS", .health), ("PRACTO", .health),
            ("CULTFIT", .health), ("HEALTHIFYME", .health), ("BOOKMYSHOW", .fun), ("PVR", .fun), ("INOX", .fun),
            ("SPOTIFY", .fun), ("HOTSTAR", .fun), ("JIOCINEMA", .fun), ("SONYLIV", .fun), ("ZEE5", .fun),
            ("STEAM", .fun), ("PLAYSTATION", .fun), ("GOOGLE PLAY", .fun),
        ]
        for (name, category) in expected {
            #expect(MerchantNames.category(for: name) == category, "\(name)")
        }
        #expect(MerchantNames.clean("URBAN COMPANY") == "Urban Company")
    }

    @Test func j10SameMerchantAliases() {
        #expect(MerchantNames.sameMerchant("Bangalore Electricity", "BESCOM"))
        #expect(MerchantNames.sameMerchant("Bangalore Electricity Supply Company", "BILLDESK*BESCOM"))
        #expect(MerchantNames.sameMerchant("MSEDCL", "Mahavitaran"))
        #expect(MerchantNames.sameMerchant("Jio", "Reliance Jio Infocomm"))
        #expect(MerchantNames.sameMerchant("Airtel", "Bharti Airtel Ltd"))
        #expect(MerchantNames.sameMerchant("LIC", "Life Insurance Corporation of India"))
        #expect(MerchantNames.sameMerchant("Rent", "Rent – October"))
        #expect(MerchantNames.sameMerchant("Bajaj Finance EMI", "BAJAJ FINANCE LTD"))
        #expect(MerchantNames.sameMerchant("Netflix", "NETFLIX.COM"))
        #expect(!MerchantNames.sameMerchant("Jio", "JioMart"))
        #expect(!MerchantNames.sameMerchant("Jio bill", "JIOMART ORDER"))
        #expect(!MerchantNames.sameMerchant("Rent", "Rentomojo"))
        #expect(!MerchantNames.sameMerchant("Air India", "Air Asia"))
    }

    @Test func k3RulesMatchWholeWords() {
        #expect(MerchantNames.ruleMatches("ola", "Ola"))
        #expect(MerchantNames.ruleMatches("ola", "OLA CABS"))
        #expect(!MerchantNames.ruleMatches("ola", "Coca Cola"))
        #expect(!MerchantNames.ruleMatches("ola", "Motorola"))
        #expect(MerchantNames.ruleMatches("Swiggy", "swiggy instamart"))
        #expect(MerchantNames.ruleMatches("air india", "Air India Express"))
        #expect(!MerchantNames.ruleMatches("india air", "Air India"))
        #expect(MerchantNames.ruleMatches("domino", "Domino's"))
        #expect(!MerchantNames.ruleMatches("", "Swiggy"))
    }
}
