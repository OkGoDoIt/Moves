import Foundation

/// Which questions a year is worth asking, and in what order.
///
/// The aim is the fewest questions that move the story's numbers the most. Each candidate
/// carries an `impact`: the largest share of a headline number its answer can change.
/// Anything under `YearReviewRules.minimumQuestionImpact` is not asked, and at most
/// `YearReviewRules.maximumQuestions` are. There are four kinds, because the timeline is
/// unsure in four ways that matter:
///
/// 1. Flights. A flight is found from speed and distance alone, and one long flight can be
///    a third of the year's distance. One screen, every flight Moves found a switch, and
///    the jumps that may have been a drive or a train offered switched off. With a
///    ledger of confirmations only the flights it does not hold are in doubt, so the
///    impact is the distance nobody has checked over all air distance.
///
/// 2. Trip groups. Trips whose way of travel the classifier gave up on are the largest
///    hole in ground travel, but asking about them one by one would be hundreds of
///    questions. They are asked about in bulk: grouped by the country they started in and
///    by how fast they went (on foot, bike to city traffic, open road), because one answer
///    usually fits a whole group ("in Vietnam, at 25 km/h, that was the motorbike"). The
///    impact is the group's share of ground distance or of ground time, whichever is
///    larger. At most `YearReviewTuning.maximumTripGroupQuestions` are asked.
///
/// 3. Drift. Hours-long trips that went almost nowhere are the phone's position wandering
///    indoors. They add little distance but a lot of time moving, so the impact is their
///    share of ground time (or distance, if larger). One yes or no for all of them.
///
/// 4. City names. Changes no number, but the top cities are named on every frame and a
///    geocoder's name is often not what the person calls the place. A fixed, lowest
///    impact, and only the top `YearReviewTuning.cityNameCount`.
///
/// To ask more or less, change the thresholds in `YearReviewRules` and `YearReviewTuning`;
/// to change how trips are grouped, change `YearReviewAnalysis.groupID` and the speed
/// bands. Group ids must stay stable from run to run, or stored answers stop applying.
enum YearReviewQuestionBuilder {
    static func build(
        source: YearReviewSource,
        flights: [ConfirmedFlight],
        answers: YearReviewAnswers,
        now: Date = .now,
        airports: AirportIndex? = AirportIndex.bundled
    ) -> [YearReviewQuestion] {
        let analysis = YearReviewAnalysis(source: source, answers: answers, now: now, airports: airports)
        let resolution = YearReviewFlights.resolve(
            planeParts: analysis.planeParts,
            inferred: analysis.inferredFlights,
            ledger: flights,
            year: source.year,
            answers: answers,
            now: now,
            airports: airports
        )
        let places = YearReviewPlaces.build(source: source, answers: answers, now: now)
        return build(analysis: analysis, resolution: resolution, places: places, answers: answers)
    }

    static func build(
        analysis: YearReviewAnalysis,
        resolution: YearReviewFlightResolution,
        places: YearReviewPlaces,
        answers: YearReviewAnswers
    ) -> [YearReviewQuestion] {
        let year = analysis.year
        let floor = YearReviewRules.minimumQuestionImpact
        func isOpen(_ question: YearReviewQuestion) -> Bool {
            question.impact >= floor && !answers.answeredQuestionIDs.contains(question.id)
        }

        // The flights question and the city names always have room.
        var reserved: [YearReviewQuestion] = []
        if !resolution.candidates.isEmpty {
            let question = YearReviewQuestion(
                id: flightsQuestionID(year: year),
                kind: .flights(resolution.candidates),
                impact: resolution.questionImpact
            )
            if isOpen(question) { reserved.append(question) }
        }

        var ranked = tripGroupQuestions(analysis: analysis, answers: answers).filter(isOpen)
        ranked = Array(sortedByImpact(ranked).prefix(YearReviewTuning.maximumTripGroupQuestions))
        if let drift = driftQuestion(analysis: analysis), isOpen(drift) {
            ranked.append(drift)
        }

        var trailing: [YearReviewQuestion] = []
        let names = places.cities.filter(\.qualifies).prefix(YearReviewTuning.cityNameCount).map { city in
            YearReviewQuestion.CityName(
                id: city.id,
                currentName: city.name,
                countryCode: city.countryCode,
                hours: city.hours
            )
        }
        if !names.isEmpty {
            let question = YearReviewQuestion(
                id: cityNamesQuestionID(year: year),
                kind: .cityNames(Array(names)),
                impact: YearReviewTuning.cityNamesImpact
            )
            if isOpen(question) { trailing.append(question) }
        }

        let room = max(YearReviewRules.maximumQuestions - reserved.count - trailing.count, 0)
        let chosen = reserved + Array(sortedByImpact(ranked).prefix(room)) + trailing
        return Array(sortedByImpact(chosen).prefix(YearReviewRules.maximumQuestions))
    }

    static func flightsQuestionID(year: Int) -> String { "flights-\(year)" }
    static func driftQuestionID(year: Int) -> String { "drift-\(year)" }
    static func cityNamesQuestionID(year: Int) -> String { "cities-\(year)" }

    /// Largest impact first; equals keep the order they came in.
    static func sortedByImpact(_ questions: [YearReviewQuestion]) -> [YearReviewQuestion] {
        questions.enumerated()
            .sorted { lhs, rhs in
                if lhs.element.impact != rhs.element.impact { return lhs.element.impact > rhs.element.impact }
                return lhs.offset < rhs.offset
            }
            .map { $0.element }
    }

    // MARK: Trip groups

    /// One question per group of unidentified trips. A group that has an answer is still
    /// listed: `answeredQuestionIDs` alone decides what is asked, so "Ask me again" (which
    /// clears it and keeps the answers) brings the question back with its earlier answer.
    static func tripGroupQuestions(
        analysis: YearReviewAnalysis,
        answers: YearReviewAnswers
    ) -> [YearReviewQuestion] {
        var members: [String: [YearReviewAnalysis.GroundPart]] = [:]
        var order: [String] = []
        for item in analysis.ground {
            guard let id = item.groupID else { continue }
            if members[id] == nil { order.append(id) }
            members[id, default: []].append(item)
        }
        let groundMeters = analysis.rawGroundMeters
        let groundSeconds = analysis.rawGroundSeconds

        var questions: [YearReviewQuestion] = []
        for id in order {
            guard let items = members[id], let first = items.first else { continue }
            let meters = items.reduce(0.0) { $0 + max($1.part.meters, 0) }
            let seconds = items.reduce(0.0) { $0 + max($1.part.duration, 0) }
            let speeds = items.map(\.part.speed).sorted()
            let group = YearReviewQuestion.TripGroup(
                id: id,
                placeName: first.countryCode.map { PlacesGeography.countryName(forCountryCode: $0) }
                    ?? YearReviewDataCopy.elsewhere,
                countryCode: first.countryCode,
                tripCount: items.count,
                meters: meters,
                seconds: seconds,
                typicalSpeed: speeds.isEmpty ? 0 : speeds[speeds.count / 2],
                examples: examples(from: items.map(\.part)),
                options: options(for: first.band)
            )
            let impact = max(share(meters, of: groundMeters), share(seconds, of: groundSeconds))
            questions.append(YearReviewQuestion(id: id, kind: .tripGroup(group), impact: impact))
        }
        return questions
    }

    /// Answers offered for a speed band, likeliest first. "Not real trips" and "Not sure"
    /// are added by the question screen.
    static func options(for band: YearReviewSpeedBand) -> [YearReviewQuestion.ModeOption] {
        switch band {
        case .slow:
            return [builtIn(.walking), builtIn(.running), builtIn(.boat)]
        case .mid:
            return [motorbike, builtIn(.automotive), builtIn(.cycling), bus, builtIn(.boat)]
        case .fast:
            return [builtIn(.automotive), bus, builtIn(.train), motorbike]
        }
    }

    static var motorbike: YearReviewQuestion.ModeOption {
        custom(id: "motorbike", symbol: "scooter")
    }

    static var bus: YearReviewQuestion.ModeOption {
        custom(id: "bus", symbol: "bus.fill")
    }

    private static func builtIn(_ mode: TransportMode) -> YearReviewQuestion.ModeOption {
        YearReviewQuestion.ModeOption(
            id: mode.rawValue,
            label: YearReviewDataCopy.optionLabel(id: mode.rawValue),
            symbol: mode.symbolName
        )
    }

    private static func custom(id: String, symbol: String) -> YearReviewQuestion.ModeOption {
        YearReviewQuestion.ModeOption(id: id, label: YearReviewDataCopy.optionLabel(id: id), symbol: symbol)
    }

    // MARK: Drift

    static func driftQuestion(analysis: YearReviewAnalysis) -> YearReviewQuestion? {
        let items = analysis.ground.filter(\.isDrift)
        guard !items.isEmpty else { return nil }
        let meters = items.reduce(0.0) { $0 + max($1.part.meters, 0) }
        let seconds = items.reduce(0.0) { $0 + max($1.part.duration, 0) }
        let group = YearReviewQuestion.DriftGroup(
            tripCount: items.count,
            meters: meters,
            seconds: seconds,
            examples: examples(from: items.map(\.part), longestBy: \.duration)
        )
        let impact = max(
            share(seconds, of: analysis.rawGroundSeconds),
            share(meters, of: analysis.rawGroundMeters)
        )
        return YearReviewQuestion(id: driftQuestionID(year: analysis.year), kind: .drift(group), impact: impact)
    }

    // MARK: Shared

    /// The three trips of a group that say the most about it, each trip once.
    private static func examples(
        from parts: [YearReviewSource.Part],
        longestBy measure: KeyPath<YearReviewSource.Part, Double> = \.meters
    ) -> [YearReviewQuestion.Example] {
        let sorted = parts.sorted {
            let lhs = $0[keyPath: measure]
            let rhs = $1[keyPath: measure]
            if lhs != rhs { return lhs > rhs }
            return $0.start < $1.start
        }
        var seen: Set<UUID> = []
        var result: [YearReviewQuestion.Example] = []
        for part in sorted where seen.insert(part.moveID).inserted {
            result.append(YearReviewQuestion.Example(
                id: part.moveID,
                start: part.start,
                fromName: part.startName,
                toName: part.endName,
                fromCity: part.startCityName,
                toCity: part.endCityName,
                meters: max(part.meters, 0),
                seconds: max(part.duration, 0)
            ))
            if result.count == 3 { break }
        }
        return result
    }

    private static func share(_ part: Double, of whole: Double) -> Double {
        guard whole > 0 else { return 0 }
        return min(max(part / whole, 0), 1)
    }
}
