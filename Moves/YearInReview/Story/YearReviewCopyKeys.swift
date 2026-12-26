import Foundation

/// Every key the story frames read from `YearReviewCopy.json`. Views use these cases, never
/// a string literal, so `YearReviewCopyTests` can check the JSON holds each one.
/// (Written together with the JSON; add a key to both.)
enum YearReviewCopyKey: String, CaseIterable, Sendable {
    // unit
    case unitMi = "unit.mi"
    case unitKm = "unit.km"
    case unitMiles = "unit.miles"
    case unitKilometers = "unit.kilometers"
    case unitDistance = "unit.distance"

    // format
    case formatDurationDaysHours = "format.duration.daysHours"
    case formatDurationDays = "format.duration.days"
    case formatDurationHoursMinutes = "format.duration.hoursMinutes"
    case formatDurationHours = "format.duration.hours"
    case formatDurationMinutes = "format.duration.minutes"
    case formatPercent = "format.percent"
    case formatPercentUp = "format.percent.up"
    case formatPercentDown = "format.percent.down"
    case formatTimes = "format.times"
    case formatHourRangeSamePeriod = "format.hourRange.samePeriod"
    case formatHourRangeMixedPeriod = "format.hourRange.mixedPeriod"
    case formatHourRangePlain = "format.hourRange.plain"
    case formatCityDays = "format.cityDays"
    case formatListSeparator = "format.listSeparator"
    case formatRoute = "format.route"
    case formatUnitsJoiner = "format.unitsJoiner"

    // chapter
    case chapter = "chapter"

    // region
    case regionAfrica = "region.Africa"
    case regionAsia = "region.Asia"
    case regionEurope = "region.Europe"
    case regionNorthAmerica = "region.NorthAmerica"
    case regionSouthAmerica = "region.SouthAmerica"
    case regionOceania = "region.Oceania"
    case regionAntarctica = "region.Antarctica"
    case regionOther = "region.Other"

    // mode
    case modeWalking = "mode.walking"
    case modeRunning = "mode.running"
    case modeCycling = "mode.cycling"
    case modeAutomotive = "mode.automotive"
    case modeTrain = "mode.train"
    case modeBoat = "mode.boat"
    case modeSwimming = "mode.swimming"
    case modeUnknown = "mode.unknown"

    // option
    case optionMotorbike = "option.motorbike"
    case optionBus = "option.bus"
    case optionWalking = "option.walking"
    case optionRunning = "option.running"
    case optionCycling = "option.cycling"
    case optionAutomotive = "option.automotive"
    case optionTrain = "option.train"
    case optionBoat = "option.boat"

    // data: names the data layer gives a flight's end, a flight candidate, and a trip group
    case flightUnknownPlace = "flight.unknownPlace"
    case flightsNoteNotInLedger = "flights.note.notInLedger"
    case flightsNoteInferred = "flights.note.inferred"
    case flightsNotePossible = "flights.note.possible"
    case questionTripGroupElsewhere = "question.tripGroup.elsewhere"

    // cover
    case coverKicker = "cover.kicker"
    case coverTitleLine1 = "cover.title.line1"
    case coverTitleLine2 = "cover.title.line2"
    case coverStampAir = "cover.stamp.air"
    case coverStampGround = "cover.stamp.ground"
    case coverPostmarkRoute = "cover.postmark.route"
    case coverPostmarkFallback = "cover.postmark.fallback"
    case coverCityDaysOne = "cover.city.days.one"
    case coverCityDaysOther = "cover.city.days.other"
    case coverRouteLine1 = "cover.route.line1"
    case coverRouteLine2 = "cover.route.line2"
    case coverCalloutCountriesOne = "cover.callout.countries.one"
    case coverCalloutCountriesOther = "cover.callout.countries.other"
    case coverCalloutCitiesOne = "cover.callout.cities.one"
    case coverCalloutCitiesOther = "cover.callout.cities.other"
    case coverCalloutPlanet = "cover.callout.planet"
    case coverCalloutDistance = "cover.callout.distance"
    case coverStatActiveDaysOne = "cover.stat.activeDays.one"
    case coverStatActiveDaysOther = "cover.stat.activeDays.other"
    case coverStatGround = "cover.stat.ground"
    case coverStatAir = "cover.stat.air"
    case coverStatFoot = "cover.stat.foot"
    case coverStatWalking = "cover.stat.walking"
    case coverStatRunning = "cover.stat.running"
    case coverStatStreakOne = "cover.stat.streak.one"
    case coverStatStreakOther = "cover.stat.streak.other"
    case coverStatCitiesOne = "cover.stat.cities.one"
    case coverStatCitiesOther = "cover.stat.cities.other"
    case coverStatCountriesOne = "cover.stat.countries.one"
    case coverStatCountriesOther = "cover.stat.countries.other"
    case coverNoCities = "cover.noCities"

    // countries
    case countriesTitleLine1 = "countries.title.line1"
    case countriesTitleLine2 = "countries.title.line2"
    case countriesNoteLine1One = "countries.note.line1.one"
    case countriesNoteLine1Other = "countries.note.line1.other"
    case countriesNoteLine2Single = "countries.note.line2.single"
    case countriesNoteLine2Many = "countries.note.line2.many"
    case countriesDaysOne = "countries.days.one"
    case countriesDaysOther = "countries.days.other"
    case countriesCitiesOne = "countries.cities.one"
    case countriesCitiesOther = "countries.cities.other"
    case countriesShareOfYear = "countries.shareOfYear"
    case countriesVs = "countries.vs"
    case countriesTakeawaySingleOne = "countries.takeaway.single.one"
    case countriesTakeawaySingleOther = "countries.takeaway.single.other"
    case countriesTakeawayLeadsBoth = "countries.takeaway.leadsBoth"
    case countriesTakeawayMoreTimeMoreCities = "countries.takeaway.moreTimeMoreCities"
    case countriesTakeawayMoreTimeSameCities = "countries.takeaway.moreTimeSameCities"
    case countriesBarTitle = "countries.bar.title"
    case countriesBarSegment = "countries.bar.segment"
    case countriesBarCaptionOthersOne = "countries.bar.caption.others.one"
    case countriesBarCaptionOthersOther = "countries.bar.caption.others.other"
    case countriesBarCaptionOthersOnlyOne = "countries.bar.caption.othersOnly.one"
    case countriesBarCaptionOthersOnlyOther = "countries.bar.caption.othersOnly.other"
    case countriesBarCaptionRest = "countries.bar.caption.rest"
    case countriesStampsTitle = "countries.stamps.title"
    case countriesStampsCities = "countries.stamps.cities"
    case countriesStampDaysOne = "countries.stamp.days.one"
    case countriesStampDaysOther = "countries.stamp.days.other"
    case countriesStampHoursOne = "countries.stamp.hours.one"
    case countriesStampHoursOther = "countries.stamp.hours.other"
    case countriesStampTransit = "countries.stamp.transit"
    case countriesStampsMore = "countries.stamps.more"
    case countriesEmpty = "countries.empty"

    // cities
    case citiesTitleOne = "cities.title.one"
    case citiesTitleOther = "cities.title.other"
    case citiesSubtitle = "cities.subtitle"
    case citiesGridInRegion = "cities.grid.inRegion"
    case citiesGridElsewhere = "cities.grid.elsewhere"
    case citiesLegendItem = "cities.legend.item"
    case citiesLegendMore = "cities.legend.more"
    case citiesFooterOne = "cities.footer.one"
    case citiesFooterOther = "cities.footer.other"
    case citiesListDays = "cities.list.days"
    case citiesEmptyTitle = "cities.empty.title"
    case citiesEmptyNote = "cities.empty.note"

    // transport
    case transportTitleLine1 = "transport.title.line1"
    case transportTitleLine2 = "transport.title.line2"
    case transportPassHeader = "transport.pass.header"
    case transportPassDistance = "transport.pass.distance"
    case transportPassTimeAloft = "transport.pass.timeAloft"
    case transportPassAroundEarth = "transport.pass.aroundEarth"
    case transportPassVersus = "transport.pass.versus"
    case transportPassSeat = "transport.pass.seat"
    case transportPassTopRoute = "transport.pass.topRoute"
    case transportPassFlightsOne = "transport.pass.flights.one"
    case transportPassFlightsOther = "transport.pass.flights.other"
    case transportPassFlightsLabel = "transport.pass.flightsLabel"
    case transportPassConfirmed = "transport.pass.confirmed"
    case transportPassEstimated = "transport.pass.estimated"
    case transportGroundPassHeader = "transport.groundPass.header"
    case transportGroundPassDistance = "transport.groundPass.distance"
    case transportGroundPassTime = "transport.groundPass.time"
    case transportGroundPassActiveDays = "transport.groundPass.activeDays"
    case transportGroundPassStubTitle = "transport.groundPass.stubTitle"
    case transportGroundPassStubLabel = "transport.groundPass.stubLabel"
    case transportNoteAirShare = "transport.note.airShare"
    case transportNoteAirShareBoth = "transport.note.airShareBoth"
    case transportGroundTitle = "transport.ground.title"
    case transportOtherLabel = "transport.other.label"
    case transportUnidentifiedLabel = "transport.unidentified.label"
    case transportNoteUnidentified = "transport.note.unidentified"
    case transportNoteOther = "transport.note.other"
    case transportStepsLabel = "transport.steps.label"
    case transportStepsLabelNoDistance = "transport.steps.labelNoDistance"
    case transportStepsSince = "transport.steps.since"
    case transportMovingLabel = "transport.moving.label"
    case transportMedalMarathons = "transport.medal.marathons"
    case transportMedalMarathonsLine1 = "transport.medal.marathons.line1"
    case transportMedalMarathonsLine2 = "transport.medal.marathons.line2"
    case transportMedalMonth = "transport.medal.month"
    case transportMedalMonthLine1 = "transport.medal.month.line1"
    case transportMedalMonthLine2 = "transport.medal.month.line2"
    case transportMedalDays = "transport.medal.days"
    case transportMedalDaysLine1 = "transport.medal.days.line1"
    case transportMedalDaysLine2 = "transport.medal.days.line2"

    // on foot
    case footTitleLine1 = "foot.title.line1"
    case footTitleLine2 = "foot.title.line2"
    case footTotalCaption = "foot.total.caption"
    case footMonthsLabel = "foot.months.label"
    case footMonthsPeak = "foot.months.peak"
    case footMonthsEmpty = "foot.months.empty"
    case footStepsCaption = "foot.steps.caption"
    case footAverageCaption = "foot.average.caption"
    case footBestCaption = "foot.best.caption"
    case footWalking = "foot.walking"
    case footRunning = "foot.running"
    case footRunningShort = "foot.runningShort"

    // rhythm
    case rhythmTitleLine1 = "rhythm.title.line1"
    case rhythmTitleLine2 = "rhythm.title.line2"
    case rhythmMonthsLabel = "rhythm.months.label"
    case rhythmMonthsPeak = "rhythm.months.peak"
    case rhythmMonthsEmpty = "rhythm.months.empty"
    case rhythmClockCaption = "rhythm.clock.caption"
    case rhythmWeekLabel = "rhythm.week.label"
    case rhythmWeekCaption = "rhythm.week.caption"
    case rhythmWeekFlat = "rhythm.week.flat"
    case rhythmStreakLabelOne = "rhythm.streak.label.one"
    case rhythmStreakLabelOther = "rhythm.streak.label.other"
    case rhythmActiveDaysOne = "rhythm.activeDays.one"
    case rhythmActiveDaysOther = "rhythm.activeDays.other"
    case rhythmNoRhythmStreakOne = "rhythm.noRhythm.streak.one"
    case rhythmNoRhythmStreakOther = "rhythm.noRhythm.streak.other"
    case rhythmNoRhythmStreakCaption = "rhythm.noRhythm.streakCaption"
    case rhythmNoRhythmActiveOne = "rhythm.noRhythm.active.one"
    case rhythmNoRhythmActiveOther = "rhythm.noRhythm.active.other"
    case rhythmNoRhythmShare = "rhythm.noRhythm.share"
    case rhythmNoRhythmHomeOne = "rhythm.noRhythm.home.one"
    case rhythmNoRhythmHomeOther = "rhythm.noRhythm.home.other"
    case rhythmCloserLine1 = "rhythm.closer.line1"
    case rhythmCloserLine2 = "rhythm.closer.line2"
    case rhythmListTitle = "rhythm.list.title"
    case rhythmListCountriesOne = "rhythm.list.countries.one"
    case rhythmListCountriesOther = "rhythm.list.countries.other"
    case rhythmListNextCountry = "rhythm.list.nextCountry"
    case rhythmListBeatGround = "rhythm.list.beatGround"
    case rhythmListBeatStreak = "rhythm.list.beatStreak"

    // neon
    case neonKicker = "neon.kicker"
    case neonTitleLine1 = "neon.title.line1"
    case neonTitleLine2 = "neon.title.line2"
    case neonSubtitleFlights = "neon.subtitle.flights"
    case neonSubtitlePlaces = "neon.subtitle.places"
    case neonRoute = "neon.route"
    case neonCityLabel = "neon.city.label"
    case neonMonthsLabel = "neon.months.label"
    case neonMonthsPeak = "neon.months.peak"
    case neonStatAir = "neon.stat.air"
    case neonStatAloft = "neon.stat.aloft"
    case neonStatGround = "neon.stat.ground"
    case neonStatCitiesOne = "neon.stat.cities.one"
    case neonStatCitiesOther = "neon.stat.cities.other"
    case neonStatActiveDaysOne = "neon.stat.activeDays.one"
    case neonStatActiveDaysOther = "neon.stat.activeDays.other"
    case neonStatStreak = "neon.stat.streak"
    case neonStatActiveCaptionOne = "neon.stat.activeCaption.one"
    case neonStatActiveCaptionOther = "neon.stat.activeCaption.other"
    case neonLegendFlights = "neon.legend.flights"
    case neonLegendElsewhere = "neon.legend.elsewhere"

    // story
    case storyShare = "story.share"
    case storyShareAll = "story.share.all"
    case storyShareCurrent = "story.share.current"
    case storyShareVideo = "story.share.video"
    case storyUnitsLabel = "story.units.label"
    case storyUnitsPhone = "story.units.phone"
    case storyUnitsImperial = "story.units.imperial"
    case storyUnitsMetric = "story.units.metric"
    case storyUnitsBoth = "story.units.both"
    case storyPhotos = "story.photos"
    case storyRenderingVideo = "story.renderingVideo"
    case storyVideoName = "story.videoName"
    case storyStyleScrapbook = "story.style.scrapbook"
    case storyStyleNeon = "story.style.neon"
    case storyStyleLabel = "story.style.label"
    case storyRendering = "story.rendering"
    case storyClose = "story.close"
    case storyPage = "story.page"

    func text(_ values: [String: String] = [:]) -> String {
        YearReviewCopy.text(rawValue, values)
    }

    /// For a key ending in `.one`: the wording for `count`, from this key or its `.other` twin.
    func counted(_ count: Int, _ values: [String: String] = [:]) -> String {
        guard count != 1, rawValue.hasSuffix(".one") else { return text(values) }
        return YearReviewCopy.text(String(rawValue.dropLast(4)) + ".other", values)
    }
}

enum YearReviewCopyKeys {
    /// What `YearReviewCopyTests` checks against the JSON.
    static let allKeys: [String] = YearReviewCopyKey.allCases.map(\.rawValue)

    /// Stems that must have both a `.one` and an `.other` key.
    static let pluralStems: [String] = [
        "cover.city.days",
        "cover.callout.countries",
        "cover.callout.cities",
        "cover.stat.activeDays",
        "cover.stat.streak",
        "cover.stat.cities",
        "cover.stat.countries",
        "countries.note.line1",
        "countries.days",
        "countries.cities",
        "countries.takeaway.single",
        "countries.bar.caption.others",
        "countries.bar.caption.othersOnly",
        "countries.stamp.days",
        "countries.stamp.hours",
        "cities.title",
        "cities.footer",
        "transport.pass.flights",
        "rhythm.streak.label",
        "rhythm.activeDays",
        "rhythm.noRhythm.streak",
        "rhythm.noRhythm.active",
        "rhythm.noRhythm.home",
        "rhythm.list.countries",
        "neon.stat.cities",
        "neon.stat.activeDays",
        "neon.stat.activeCaption"
    ]

}
