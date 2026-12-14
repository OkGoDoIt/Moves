import SwiftUI

/// One question, drawn by its kind.
struct YearReviewQuestionView: View {
    let session: YearReviewSession
    let question: YearReviewQuestion

    var body: some View {
        switch question.kind {
        case .flights(let candidates):
            YearReviewFlightsQuestionView(session: session, questionID: question.id, candidates: candidates)
        case .tripGroup(let group):
            YearReviewTripGroupQuestionView(session: session, questionID: question.id, group: group)
        case .drift(let group):
            YearReviewDriftQuestionView(session: session, questionID: question.id, group: group)
        case .cityNames(let cities):
            YearReviewCityNamesQuestionView(session: session, questionID: question.id, cities: cities)
        }
    }
}

// MARK: - Flights

/// "Are these your flights?": every flight a row with a switch.
struct YearReviewFlightsQuestionView: View {
    let session: YearReviewSession
    let questionID: String
    let candidates: [YearReviewQuestion.FlightCandidate]
    @State private var counted: [String: Bool]

    init(session: YearReviewSession, questionID: String, candidates: [YearReviewQuestion.FlightCandidate]) {
        self.session = session
        self.questionID = questionID
        self.candidates = candidates
        let answers = session.answers
        let initial = candidates.reduce(into: [String: Bool]()) { choices, candidate in
            choices[candidate.id] = candidate.isCounted(in: answers)
        }
        _counted = State(initialValue: initial)
    }

    var body: some View {
        List {
            Section {
                YearReviewLead(
                    title: YearReviewFlowKey.questionFlightsTitle.text(),
                    message: YearReviewFlowKey.questionFlightsBody.text()
                )
            }
            Section {
                ForEach(candidates) { candidate in
                    YearReviewFlightCandidateRow(candidate: candidate, isCounted: binding(for: candidate.id))
                }
            } footer: {
                Text(summary)
            }
        }
        .listStyle(.insetGrouped)
        .safeAreaInset(edge: .bottom) {
            YearReviewActionBar {
                YearReviewPrimaryButton(title: YearReviewFlowKey.proceed.text()) {
                    session.answerFlights(counted, questionID: questionID)
                }
            }
        }
    }

    private func binding(for id: String) -> Binding<Bool> {
        Binding(
            get: { counted[id] ?? false },
            set: { counted[id] = $0 }
        )
    }

    private var summary: String {
        let chosen = candidates.filter { counted[$0.id] ?? false }
        guard !chosen.isEmpty else { return YearReviewFlowKey.questionFlightsSummaryNone.text() }
        let meters = chosen.reduce(0) { $0 + $1.flight.meters }
        return YearReviewFlowKey.counted(
            chosen.count,
            one: .questionFlightsSummaryOne,
            other: .questionFlightsSummaryOther,
            ["distance": YearReviewFlowFormat.distance(meters)]
        )
    }
}

private struct YearReviewFlightCandidateRow: View {
    let candidate: YearReviewQuestion.FlightCandidate
    @Binding var isCounted: Bool

    var body: some View {
        Toggle(isOn: $isCounted) {
            VStack(alignment: .leading, spacing: 3) {
                Text(route)
                    .font(.headline)
                Text(detail)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                if let note = candidate.note, !note.isEmpty {
                    Text(note)
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            }
            .fixedSize(horizontal: false, vertical: true)
        }
        .accessibilityLabel(YearReviewFlowKey.questionFlightsToggle.text(["route": route]))
        .accessibilityValue(detail)
    }

    private var route: String { YearReviewFlowFormat.route(candidate.flight) }

    /// "Mar 14 · 6,927 mi · UA 869"
    private var detail: String {
        var parts = [
            YearReviewFlowFormat.day(candidate.flight.departure),
            YearReviewFlowFormat.distance(candidate.flight.meters),
        ]
        if let number = candidate.flight.flightNumber, !number.isEmpty {
            parts.append(number)
        }
        return parts.joined(separator: " · ")
    }
}

// MARK: - Examples

/// Up to three trips that help the person recognise a group.
private struct YearReviewExamplesSection: View {
    let examples: [YearReviewQuestion.Example]

    var body: some View {
        if !examples.isEmpty {
            Section {
                ForEach(examples.prefix(3)) { example in
                    VStack(alignment: .leading, spacing: 3) {
                        Text(YearReviewFlowFormat.route(example))
                            .font(.subheadline.weight(.medium))
                        Text(detail(example))
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityElement(children: .combine)
                }
            } header: {
                Text(YearReviewFlowKey.examples.text())
            }
        }
    }

    /// "Mar 14 · 3.2 mi · 14 min"
    private func detail(_ example: YearReviewQuestion.Example) -> String {
        let measure = YearReviewFlowKey.exampleDetail.text([
            "distance": YearReviewFlowFormat.distance(example.meters),
            "time": YearReviewFlowFormat.duration(example.seconds),
        ])
        return "\(YearReviewFlowFormat.day(example.start)) · \(measure)"
    }
}

// MARK: - Trip group

/// "N trips in <place> couldn't be identified": one tap on a way of travel answers.
struct YearReviewTripGroupQuestionView: View {
    let session: YearReviewSession
    let questionID: String
    let group: YearReviewQuestion.TripGroup

    var body: some View {
        List {
            Section {
                YearReviewLead(title: title, message: message)
            }
            YearReviewExamplesSection(examples: group.examples)
            Section {
                ForEach(group.options) { option in
                    YearReviewOptionRow(
                        title: option.label,
                        detail: nil,
                        symbol: option.symbol,
                        isChosen: previous == .mode(option)
                    ) {
                        answer(.mode(option))
                    }
                }
                YearReviewOptionRow(
                    title: YearReviewFlowKey.optionNotTrips.text(),
                    detail: YearReviewFlowKey.optionNotTripsDetail.text(),
                    symbol: "xmark.circle",
                    isChosen: previous == .notTrips
                ) {
                    answer(.notTrips)
                }
                YearReviewOptionRow(
                    title: YearReviewFlowKey.optionUnsure.text(),
                    detail: YearReviewFlowKey.optionUnsureDetail.text(),
                    symbol: "questionmark.circle",
                    isChosen: previous == .unsure
                ) {
                    answer(.unsure)
                }
            } header: {
                Text(YearReviewFlowKey.questionTripGroupOptions.text())
            }
        }
        .listStyle(.insetGrouped)
    }

    /// What the person said the last time this was asked.
    private var previous: YearReviewAnswers.TripGroupAnswer? {
        session.answers.tripGroups[group.id]
    }

    private func answer(_ answer: YearReviewAnswers.TripGroupAnswer) {
        session.answerTripGroup(id: group.id, answer, questionID: questionID)
    }

    private var title: String {
        let place = [YearReviewFlowFormat.flag(group.countryCode), group.placeName]
            .filter { !$0.isEmpty }
            .joined(separator: " ")
        return YearReviewFlowKey.counted(
            group.tripCount,
            one: .questionTripGroupTitleOne,
            other: .questionTripGroupTitleOther,
            ["place": place]
        )
    }

    private var message: String {
        var values = [
            "distance": YearReviewFlowFormat.distance(group.meters),
            "time": YearReviewFlowFormat.duration(group.seconds),
        ]
        guard let speed = YearReviewFlowFormat.speed(group.typicalSpeed) else {
            return YearReviewFlowKey.questionTripGroupBodyNoSpeed.text(values)
        }
        values["speed"] = speed
        return YearReviewFlowKey.questionTripGroupBody.text(values)
    }
}

/// A large row that answers when tapped.
private struct YearReviewOptionRow: View {
    let title: String
    let detail: String?
    let symbol: String
    let isChosen: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 14) {
                Image(systemName: symbol)
                    .font(.title3)
                    .foregroundStyle(.tint)
                    .frame(minWidth: 32)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                        .font(.body.weight(.semibold))
                        .foregroundStyle(.primary)
                    if let detail {
                        Text(detail)
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                }
                .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 8)
                if isChosen {
                    Image(systemName: "checkmark")
                        .font(.body.weight(.semibold))
                        .foregroundStyle(.tint)
                        .accessibilityLabel(YearReviewFlowKey.optionChosen.text())
                }
            }
            .padding(.vertical, 6)
            .contentShape(Rectangle())
        }
    }
}

// MARK: - Drift

/// "N trips look like your phone wandering": leave them out, or keep them.
struct YearReviewDriftQuestionView: View {
    let session: YearReviewSession
    let questionID: String
    let group: YearReviewQuestion.DriftGroup

    var body: some View {
        List {
            Section {
                YearReviewLead(title: title, message: message)
            }
            YearReviewExamplesSection(examples: group.examples)
        }
        .listStyle(.insetGrouped)
        .safeAreaInset(edge: .bottom) {
            YearReviewActionBar {
                YearReviewPrimaryButton(title: YearReviewFlowKey.questionDriftLeaveOut.text()) {
                    session.answerDrift(leaveOut: true, questionID: questionID)
                }
                YearReviewSecondaryButton(title: YearReviewFlowKey.questionDriftKeep.text()) {
                    session.answerDrift(leaveOut: false, questionID: questionID)
                }
            }
        }
    }

    private var title: String {
        YearReviewFlowKey.counted(group.tripCount, one: .questionDriftTitleOne, other: .questionDriftTitleOther)
    }

    private var message: String {
        YearReviewFlowKey.questionDriftBody.text([
            "distance": YearReviewFlowFormat.distance(group.meters),
            "time": YearReviewFlowFormat.duration(group.seconds),
        ])
    }
}

// MARK: - City names

/// "What do you call these places?": the top cities, each name editable.
struct YearReviewCityNamesQuestionView: View {
    let session: YearReviewSession
    let questionID: String
    let cities: [YearReviewQuestion.CityName]
    @State private var names: [String: String]

    init(session: YearReviewSession, questionID: String, cities: [YearReviewQuestion.CityName]) {
        self.session = session
        self.questionID = questionID
        self.cities = cities
        let initial = cities.reduce(into: [String: String]()) { names, city in
            names[city.id] = city.currentName
        }
        _names = State(initialValue: initial)
    }

    var body: some View {
        List {
            Section {
                YearReviewLead(
                    title: YearReviewFlowKey.questionCityNamesTitle.text(),
                    message: YearReviewFlowKey.questionCityNamesBody.text()
                )
            }
            Section {
                ForEach(cities) { city in
                    YearReviewCityNameRow(city: city, name: binding(for: city.id))
                }
            }
        }
        .listStyle(.insetGrouped)
        .scrollDismissesKeyboard(.interactively)
        .safeAreaInset(edge: .bottom) {
            YearReviewActionBar {
                YearReviewPrimaryButton(title: YearReviewFlowKey.proceed.text()) {
                    session.answerCityNames(names, cities: cities, questionID: questionID)
                }
            }
        }
    }

    private func binding(for id: String) -> Binding<String> {
        Binding(
            get: { names[id] ?? "" },
            set: { names[id] = $0 }
        )
    }
}

private struct YearReviewCityNameRow: View {
    let city: YearReviewQuestion.CityName
    @Binding var name: String

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            TextField(city.currentName, text: $name)
                .font(.body.weight(.medium))
                .textInputAutocapitalization(.words)
                .autocorrectionDisabled()
                .submitLabel(.done)
                .accessibilityLabel(YearReviewFlowKey.questionCityNamesField.text(["name": city.currentName]))
            Text(caption)
                .font(.footnote)
                .foregroundStyle(.secondary)
        }
        .padding(.vertical, 2)
    }

    /// "🇻🇳 52 hr"
    private var caption: String {
        [YearReviewFlowFormat.flag(city.countryCode), YearReviewFlowFormat.hours(city.hours)]
            .filter { !$0.isEmpty }
            .joined(separator: " ")
    }
}
