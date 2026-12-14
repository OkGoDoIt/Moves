import Foundation

/// Which part of the world a country is in, by ISO 3166-1 alpha-2 code. The names are
/// fixed English keys the story groups its city grids by, not text from the system.
enum YearReviewRegions {
    static let other = "Other"

    static func region(forCountryCode code: String) -> String {
        table[code.uppercased()] ?? other
    }

    private static let table: [String: String] = {
        var table: [String: String] = [:]
        for (region, codes) in lists {
            for code in codes.split(separator: " ") {
                table[String(code)] = region
            }
        }
        return table
    }()

    private static let lists: [(String, String)] = [
        ("Africa", """
        DZ AO BJ BW BF BI CV CM CF TD KM CG CD CI DJ EG GQ ER SZ ET GA GM GH GN GW KE LS LR \
        LY MG MW ML MR MU YT MA MZ NA NE NG RE RW SH ST SN SC SL SO ZA SS SD TZ TG TN UG EH \
        ZM ZW IO TF
        """),
        ("Asia", """
        AF AM AZ BH BD BT BN KH CN CY GE HK IN ID IR IQ IL JP JO KZ KW KG LA LB MO MY MV MN \
        MM NP KP OM PK PS PH QA SA SG KR LK SY TW TJ TH TL TR TM AE UZ VN YE CX CC
        """),
        ("Europe", """
        AL AD AT BY BE BA BG HR CZ DK EE FO FI FR DE GI GR GG HU IS IE IM IT JE XK LV LI LT \
        LU MT MD MC ME NL MK NO PL PT RO RU SM RS SK SI ES SJ SE CH UA GB VA AX
        """),
        ("North America", """
        AI AG AW BS BB BZ BM BQ VG CA KY CR CU CW DM DO SV GL GD GP GT HT HN JM MQ MX MS NI \
        PA PR BL KN LC MF PM VC SX TT TC US VI UM
        """),
        ("South America", "AR BO BR CL CO EC FK GF GY PY PE SR UY VE GS BV"),
        ("Oceania", """
        AS AU CK FJ PF GU KI MH FM NR NC NZ NU NF MP PW PG PN WS SB TK TO TV VU WF HM
        """),
        ("Antarctica", "AQ")
    ]
}
