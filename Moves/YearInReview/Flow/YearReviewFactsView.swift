import SwiftUI

/// "Check the facts": the numbers the story is about to tell, in a plain list, with the
/// chance to take a city off before it does.
struct YearReviewFactsView: View {
    let session: YearReviewSession

    var body: some View {
        Group {
            if let stats = session.stats {
                factsList(stats)
            } else {
                ProgressView(YearReviewFlowKey.factsUpdating.text())
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .safeAreaInset(edge: .bottom) {
            YearReviewActionBar {
                if session.isComputing, session.stats != nil {
                    ProgressView(YearReviewFlowKey.factsUpdating.text())
                        .font(.footnote)
                }
                YearReviewPrimaryButton(title: YearReviewFlowKey.factsLooksRight.text()) {
                    session.confirmFacts()
                }
                .disabled(session.isComputing || session.stats == nil)
                Button(YearReviewFlowKey.factsAskAgain.text()) { session.reviewAnswers() }
                    .padding(.vertical, 4)
            }
        }
    }

    private func factsList(_ stats: YearReviewStats) -> some View {
        List {
            Section {
                YearReviewLead(
                    title: YearReviewFlowKey.factsTitle.text(),
                    message: YearReviewFlowKey.factsBody.text()
                )
            }
            YearReviewFactsPlacesSection(stats: stats)
            YearReviewFactsCitiesSection(session: session, stats: stats)
            YearReviewFactsHiddenSection(session: session, stats: stats)
            YearReviewFactsTravelSection(stats: stats)
        }
        .listStyle(.insetGrouped)
    }
}

// MARK: - Places

private struct YearReviewFactsPlacesSection: View {
    let stats: YearReviewStats

    var body: some View {
        Section {
            LabeledContent(
                YearReviewFlowKey.factsCountries.text(),
                value: YearReviewFlowFormat.count(stats.countries.count)
            )
            if !stats.countries.isEmpty {
                Text(countryList)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            LabeledContent(
                YearReviewFlowKey.factsCities.text(),
                value: YearReviewFlowFormat.count(stats.qualifyingCities.count)
            )
        } header: {
            Text(YearReviewFlowKey.factsSectionPlaces.text())
        }
    }

    /// "🇺🇸 United States, 🇻🇳 Vietnam"
    private var countryList: String {
        stats.countries
            .map { country in
                [YearReviewFlowFormat.flag(country.id), country.name]
                    .filter { !$0.isEmpty }
                    .joined(separator: " ")
            }
            .joined(separator: ", ")
    }
}

// MARK: - Cities

private struct YearReviewFactsCitiesSection: View {
    let session: YearReviewSession
    let stats: YearReviewStats

    var body: some View {
        Section {
            if stats.qualifyingCities.isEmpty {
                Text(YearReviewFlowKey.factsCitiesNone.text(["hours": minimumHours]))
                    .foregroundStyle(.secondary)
            }
            ForEach(stats.qualifyingCities) { city in
                YearReviewFactsCityRow(city: city, isHidden: false) {
                    session.setCity(city.id, hidden: true)
                }
                .swipeActions(edge: .trailing) {
                    Button(YearReviewFlowKey.factsCityHide.text()) {
                        session.setCity(city.id, hidden: true)
                    }
                    .tint(.orange)
                }
            }
        } header: {
            Text(YearReviewFlowKey.factsCities.text())
        } footer: {
            if !stats.qualifyingCities.isEmpty {
                Text(YearReviewFlowKey.factsCitiesFooter.text(["hours": minimumHours]))
            }
        }
    }

    private var minimumHours: String {
        YearReviewFlowFormat.count(Int((YearReviewRules.minimumCityStay / 3600).rounded()))
    }
}

/// Cities the person took off the list, each with the way back.
private struct YearReviewFactsHiddenSection: View {
    let session: YearReviewSession
    let stats: YearReviewStats

    var body: some View {
        let hiddenIDs = session.answers.hiddenCityIDs
        if !hiddenIDs.isEmpty {
            let hidden = stats.cities.filter { hiddenIDs.contains($0.id) }
            Section {
                ForEach(hidden) { city in
                    YearReviewFactsCityRow(city: city, isHidden: true) {
                        session.setCity(city.id, hidden: false)
                    }
                    .swipeActions(edge: .trailing) {
                        Button(YearReviewFlowKey.factsCityShow.text()) {
                            session.setCity(city.id, hidden: false)
                        }
                        .tint(.green)
                    }
                }
                // A hidden city the numbers no longer list can still be brought back.
                if hidden.count < hiddenIDs.count {
                    Button(YearReviewFlowKey.factsHiddenShowAll.text()) {
                        session.restoreAllHiddenCities()
                    }
                }
            } header: {
                Text(YearReviewFlowKey.factsHiddenHeader.text())
            }
        }
    }
}

private struct YearReviewFactsCityRow: View {
    let city: YearReviewStats.City
    let isHidden: Bool
    let toggle: () -> Void

    var body: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(name)
                    .foregroundStyle(isHidden ? .secondary : .primary)
                // The days the story shows; hours only where the 16 hour rule is close.
                Text(city.days >= 2
                     ? YearReviewFlowKey.cityDays.text(["count": city.days.formatted()])
                     : YearReviewFlowFormat.hours(city.hours))
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
            .fixedSize(horizontal: false, vertical: true)
            .accessibilityElement(children: .combine)
            Spacer(minLength: 8)
            Button(action: toggle) {
                Image(systemName: isHidden ? "eye" : "eye.slash")
                    .font(.body)
                    .frame(minWidth: 44, minHeight: 36)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.borderless)
            .accessibilityLabel(buttonLabel)
        }
    }

    private var name: String {
        [YearReviewFlowFormat.flag(city.countryCode), city.name]
            .filter { !$0.isEmpty }
            .joined(separator: " ")
    }

    private var buttonLabel: String {
        (isHidden ? YearReviewFlowKey.factsCityShowLabel : YearReviewFlowKey.factsCityHideLabel)
            .text(["name": city.name])
    }
}

// MARK: - Travel

private struct YearReviewFactsTravelSection: View {
    let stats: YearReviewStats

    var body: some View {
        Section {
            LabeledContent(YearReviewFlowKey.factsAir.text(), value: airText)
            LabeledContent(
                YearReviewFlowKey.factsFlights.text(),
                value: YearReviewFlowFormat.count(stats.air.flights.count)
            )
            LabeledContent(
                YearReviewFlowKey.factsGround.text(),
                value: YearReviewFlowFormat.distance(stats.groundMeters)
            )
            LabeledContent(
                YearReviewFlowKey.factsIdentified.text(),
                value: YearReviewFlowFormat.percent(stats.confidence.identifiedGroundFraction)
            )
            LabeledContent(
                YearReviewFlowKey.factsActiveDays.text(),
                value: YearReviewFlowFormat.count(stats.activeDays)
            )
        } header: {
            Text(YearReviewFlowKey.factsSectionTravel.text())
        }
    }

    /// "12,340 mi · confirmed", or the plain distance when nothing was flown.
    private var airText: String {
        let distance = YearReviewFlowFormat.distance(stats.air.meters)
        guard !stats.air.flights.isEmpty else { return distance }
        let key: YearReviewFlowKey = stats.air.isConfirmed ? .factsAirConfirmed : .factsAirEstimated
        return key.text(["distance": distance])
    }
}
