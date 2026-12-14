import Foundation

/// Every key the flow reads from `YearReviewFlowCopy.json`. Views build their text from
/// these cases, never from a string literal, so `YearReviewFlowTests` can check that each
/// one has wording in the bundle.
enum YearReviewFlowKey: String, CaseIterable, Sendable {
    case entrySubtitle = "flow.entry.subtitle"
    case title = "flow.title"
    case loading = "flow.loading"
    case done = "flow.done"
    case back = "flow.back"
    case skip = "flow.skip"
    case proceed = "flow.continue"
    case cancel = "flow.cancel"
    case progress = "flow.progress"
    case failedTitle = "flow.failed.title"
    case failedRetry = "flow.failed.retry"
    case emptyTitle = "flow.empty.title"
    case emptyBody = "flow.empty.body"
    case introTitle = "flow.intro.title"
    case introBody = "flow.intro.body"
    case introQuestionsNone = "flow.intro.questions.none"
    case introQuestionsOne = "flow.intro.questions.one"
    case introQuestionsOther = "flow.intro.questions.other"
    case introStart = "flow.intro.start"
    case introSeeStory = "flow.intro.seeStory"
    case introSkip = "flow.intro.skip"
    case healthHeader = "flow.health.header"
    case healthAsk = "flow.health.ask"
    case healthFooter = "flow.health.footer"
    case photosTitle = "flow.photos.title"
    case photosStock = "flow.photos.stock"
    case photosNone = "flow.photos.none"
    case flightsHeader = "flow.flights.header"
    case flightsCountOne = "flow.flights.count.one"
    case flightsCountOther = "flow.flights.count.other"
    case flightsAdd = "flow.flights.add"
    case flightsReplace = "flow.flights.replace"
    case flightsRemove = "flow.flights.remove"
    case flightsExplainer = "flow.flights.explainer"
    case flightsImportedOne = "flow.flights.imported.one"
    case flightsImportedOther = "flow.flights.imported.other"
    case flightsImportedOtherYears = "flow.flights.imported.otherYears"
    case flightsImportedNone = "flow.flights.imported.none"
    case flightsFailed = "flow.flights.failed"
    case flightsRemoveTitle = "flow.flights.remove.title"
    case flightsRemoveBody = "flow.flights.remove.body"
    case route = "flow.route"
    case somewhere = "flow.somewhere"
    case near = "flow.near"
    case cityDays = "flow.cityDays"
    case examples = "flow.examples"
    case exampleDetail = "flow.example.detail"
    case questionFlightsTitle = "flow.question.flights.title"
    case questionFlightsBody = "flow.question.flights.body"
    case questionFlightsToggle = "flow.question.flights.toggle"
    case questionFlightsSummaryNone = "flow.question.flights.summary.none"
    case questionFlightsSummaryOne = "flow.question.flights.summary.one"
    case questionFlightsSummaryOther = "flow.question.flights.summary.other"
    case questionTripGroupTitleOne = "flow.question.tripGroup.title.one"
    case questionTripGroupTitleOther = "flow.question.tripGroup.title.other"
    case questionTripGroupBody = "flow.question.tripGroup.body"
    case questionTripGroupBodyNoSpeed = "flow.question.tripGroup.body.noSpeed"
    case questionTripGroupOptions = "flow.question.tripGroup.options"
    case optionNotTrips = "flow.option.notTrips"
    case optionNotTripsDetail = "flow.option.notTrips.detail"
    case optionUnsure = "flow.option.unsure"
    case optionUnsureDetail = "flow.option.unsure.detail"
    case optionChosen = "flow.option.chosen"
    case questionDriftTitleOne = "flow.question.drift.title.one"
    case questionDriftTitleOther = "flow.question.drift.title.other"
    case questionDriftBody = "flow.question.drift.body"
    case questionDriftLeaveOut = "flow.question.drift.leaveOut"
    case questionDriftKeep = "flow.question.drift.keep"
    case questionCityNamesTitle = "flow.question.cityNames.title"
    case questionCityNamesBody = "flow.question.cityNames.body"
    case questionCityNamesField = "flow.question.cityNames.field"
    case factsTitle = "flow.facts.title"
    case factsBody = "flow.facts.body"
    case factsUpdating = "flow.facts.updating"
    case factsSectionPlaces = "flow.facts.section.places"
    case factsSectionTravel = "flow.facts.section.travel"
    case factsCountries = "flow.facts.countries"
    case factsCities = "flow.facts.cities"
    case factsCitiesFooter = "flow.facts.cities.footer"
    case factsCitiesNone = "flow.facts.cities.none"
    case factsCityHide = "flow.facts.city.hide"
    case factsCityHideLabel = "flow.facts.city.hide.label"
    case factsCityShow = "flow.facts.city.show"
    case factsCityShowLabel = "flow.facts.city.show.label"
    case factsHiddenHeader = "flow.facts.hidden.header"
    case factsHiddenShowAll = "flow.facts.hidden.showAll"
    case factsAir = "flow.facts.air"
    case factsAirConfirmed = "flow.facts.air.confirmed"
    case factsAirEstimated = "flow.facts.air.estimated"
    case factsFlights = "flow.facts.flights"
    case factsGround = "flow.facts.ground"
    case factsIdentified = "flow.facts.identified"
    case factsActiveDays = "flow.facts.activeDays"
    case factsLooksRight = "flow.facts.looksRight"
    case factsAskAgain = "flow.facts.askAgain"
    case storyMenu = "flow.story.menu"
    case storyReviewAnswers = "flow.story.reviewAnswers"
    case storyFlights = "flow.story.flights"
    case storyClassic = "flow.story.classic"
    static let allKeys: [String] = allCases.map(\.rawValue)

    /// The wording for this key with its `{placeholders}` filled.
    func text(_ values: [String: String] = [:]) -> String {
        YearReviewCopy.text(rawValue, values)
    }

    /// Picks the wording for one or for several, and fills `{count}` beside `values`.
    static func counted(
        _ count: Int,
        one: YearReviewFlowKey,
        other: YearReviewFlowKey,
        _ values: [String: String] = [:]
    ) -> String {
        var filled = values
        filled["count"] = count.formatted()
        return (count == 1 ? one : other).text(filled)
    }
}
