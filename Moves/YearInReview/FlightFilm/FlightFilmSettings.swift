import CoreLocation
import SwiftUI

/// Everything about the video that can be changed, beside or under the live preview.
struct FlightFilmSettingsForm: View {
    @Bindable var model: FlightFilmModel
    @Binding var unitsChoice: YearReviewUnitsChoice
    var showsLooks: Bool

    var body: some View {
        Form {
            Section(FlightFilmCopyKey.layout.text()) {
                Picker(FlightFilmCopyKey.layout.text(), selection: $model.options.layout) {
                    ForEach(FlightFilmOptions.Layout.allCases) { Text($0.title).tag($0) }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .listRowInsets(EdgeInsets())
                .listRowBackground(Color.clear)
            }
            if showsLooks {
                Section(FlightFilmCopyKey.sectionLook.text()) {
                    FlightFilmLookPicker(options: $model.options)
                        .listRowInsets(EdgeInsets(top: 10, leading: 0, bottom: 10, trailing: 0))
                    picker(.routeColor, $model.options.routeColor) { $0.title(on: model.options.look) }
                    picker(.sectionShape, $model.options.shape) { $0.title }
                }
            }
            Section {
                picker(.pace, $model.options.pace) { $0.title }
                picker(.length, $model.options.lengthLimit) { $0.title }
                picker(.camera, $model.options.camera) { $0.title(in: model.options.layout) }
            } header: {
                Text(FlightFilmCopyKey.sectionSpeed.text())
            } footer: {
                if model.duration > 0 {
                    Text(FlightFilmCopyKey.lengthNow.text(["time": FlightFilmView.clock(model.duration)]))
                }
            }
            Section {
                picker(.placeNames, $model.options.placeNames) { $0.title }
                if model.options.placeNames != .none || model.options.placeList.hasCountries {
                    toggle(.flags, $model.options.showsFlags)
                }
                if model.options.placeNames != .none {
                    toggle(.arrivalDates, $model.options.showsArrivalDates)
                }
                picker(.stopovers, $model.options.shortStops) { $0.title }
                toggle(.countries, $model.options.lightsUpCountries)
                toggle(.plane, $model.options.showsPlane)
                if FlightFilmStyle.base(model.options.look).ground == .night {
                    toggle(.cityGlow, $model.options.showsCityGlow)
                }
                toggle(.groundGaps, $model.options.showsGroundGaps)
            } header: {
                Text(FlightFilmCopyKey.sectionLabels.text())
            } footer: {
                if model.options.shortStops == .visit { Text(FlightFilmCopyKey.stopoversFooter.text()) }
            }
            Section(FlightFilmCopyKey.sectionNumbers.text()) {
                toggle(.titleToggle, $model.options.showsTitle)
                if model.options.showsTitle || model.options.showsFinale {
                    TextField(FlightFilmCopyKey.titleField.text(), text: $model.options.title, prompt: Text(FlightFilmCopyKey.title.text()))
                        .submitLabel(.done)
                }
                picker(.placeList, $model.options.placeList) { $0.title }
                // Route by route has one good spot for it.
                if model.options.placeList != .none, model.options.layout == .year {
                    picker(.placeListSpot, $model.options.placeListSpot) { $0.title }
                }
                toggle(.showDate, $model.options.showsDate)
                toggle(.showDistance, $model.options.showsDistance)
                if model.options.showsDistance {
                    picker(.units, $unitsChoice) { $0.title }
                }
                toggle(.showCounts, $model.options.showsCounts)
                toggle(model.options.layout == .routes ? .showFlightBar : .showYearBar, $model.options.showsYearBar)
                toggle(.showMilestones, $model.options.showsMilestones)
                toggle(.showFinale, $model.options.showsFinale)
                if model.options.showsFinale { toggle(.showCredit, $model.options.showsCredit) }
            }
            Section {
                NavigationLink {
                    FlightFilmFlightList(model: model)
                } label: {
                    LabeledContent(FlightFilmCopyKey.flightsChosen.text(), value: flightsText)
                }
                month(.firstMonth, Binding(get: { model.options.firstMonth }, set: { value in
                    var options = model.options
                    options.firstMonth = value
                    options.lastMonth = max(options.lastMonth, value)
                    model.options = options
                }))
                month(.lastMonth, Binding(get: { model.options.lastMonth }, set: { value in
                    var options = model.options
                    options.lastMonth = value
                    options.firstMonth = min(options.firstMonth, value)
                    model.options = options
                }))
            } header: {
                Text(FlightFilmCopyKey.sectionFlights.text())
            } footer: {
                Text(FlightFilmCopyKey.flightsFooter.text())
            }
            Section {
                picker(.quality, $model.options.quality) { $0.title }
                toggle(.smooth, $model.options.isSmooth)
            } header: {
                Text(FlightFilmCopyKey.sectionQuality.text())
            } footer: {
                Text(FlightFilmCopyKey.qualityFooter.text())
            }
            Section {
                Button(FlightFilmCopyKey.reset.text(), role: .destructive) { model.options = FlightFilmOptions() }
                    .disabled(model.options == FlightFilmOptions())
            }
        }
        .disabled(model.export == .running)
    }

    private var flightsText: String {
        let count = YearReviewFormat.count(model.flights.count)
        let shown = model.shownFlightCount
        return shown == model.flights.count
            ? FlightFilmCopyKey.flightsAll.text(["count": count])
            : FlightFilmCopyKey.flightsSome.text(["shown": YearReviewFormat.count(shown), "count": count])
    }

    private func toggle(_ key: FlightFilmCopyKey, _ value: Binding<Bool>) -> some View {
        Toggle(key.text(), isOn: value)
    }

    private func picker<Choice: CaseIterable & Identifiable & Hashable>(
        _ key: FlightFilmCopyKey, _ value: Binding<Choice>, title: @escaping (Choice) -> String
    ) -> some View where Choice.AllCases: RandomAccessCollection {
        menu(key, value, Array(Choice.allCases), title: title)
    }

    private func month(_ key: FlightFilmCopyKey, _ value: Binding<Int>) -> some View {
        menu(key, value, Array(1...12)) { YearReviewFormat.monthName($0 - 1) }
    }

    private func menu<Choice: Hashable>(
        _ key: FlightFilmCopyKey, _ value: Binding<Choice>, _ choices: [Choice], title: @escaping (Choice) -> String
    ) -> some View {
        Picker(key.text(), selection: value) {
            ForEach(choices, id: \.self) { Text(title($0)).tag($0) }
        }
        // iOS 27 draws a value white at first and gray once it has changed, whatever its
        // style says. A new row for each value keeps them all white.
        .id("\(key) \(value.wrappedValue)")
    }
}

/// Each flight of the year with a switch.
private struct FlightFilmFlightList: View {
    @Bindable var model: FlightFilmModel

    var body: some View {
        List {
            Section {
                ForEach(model.flights) { flight in
                    Toggle(isOn: Binding(
                        get: { !model.options.excludedFlightIDs.contains(flight.id) },
                        set: { isShown in
                            if isShown {
                                model.options.excludedFlightIDs.remove(flight.id)
                            } else {
                                model.options.excludedFlightIDs.insert(flight.id)
                            }
                        }
                    )) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(FlightFilmCopyKey.flightRoute.text(["from": flight.from.name, "to": flight.to.name]))
                            Text(date(flight))
                                .font(.footnote)
                                .foregroundStyle(.secondary)
                        }
                    }
                }
            } footer: {
                Text(FlightFilmCopyKey.flightsFooter.text())
            }
        }
        .navigationTitle(FlightFilmCopyKey.flightsChosen.text())
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button(FlightFilmCopyKey.flightsSelectAll.text()) {
                    model.options.excludedFlightIDs.subtract(model.flights.map(\.id))
                }
                .disabled(model.options.excludedFlightIDs.isDisjoint(with: model.flights.map(\.id)))
            }
        }
    }

    /// On the clock of the place it left from.
    private func date(_ flight: YearReviewStats.Flight) -> String {
        var style = Date.FormatStyle(date: .abbreviated, time: .omitted)
        style.timeZone = PlaceTimeZone.timeZone(at: CLLocationCoordinate2D(latitude: flight.from.latitude, longitude: flight.from.longitude))
            ?? .autoupdatingCurrent
        return flight.departure.formatted(style)
    }
}

// MARK: - Names of the choices

extension FlightFilmOptions.Look {
    var title: String {
        switch self {
        case .neon: return FlightFilmCopyKey.lookNeon.text()
        case .gold: return FlightFilmCopyKey.lookGold.text()
        case .daylight: return FlightFilmCopyKey.lookDaylight.text()
        case .atlas: return FlightFilmCopyKey.lookAtlas.text()
        case .mono: return FlightFilmCopyKey.lookMono.text()
        }
    }
}

extension FlightFilmOptions.Shape {
    var title: String {
        switch self {
        case .story: return FlightFilmCopyKey.shapeStory.text()
        case .portrait: return FlightFilmCopyKey.shapePortrait.text()
        case .square: return FlightFilmCopyKey.shapeSquare.text()
        case .wide: return FlightFilmCopyKey.shapeWide.text()
        }
    }
}

extension FlightFilmOptions.RouteColor {
    func title(on look: FlightFilmOptions.Look) -> String {
        switch self {
        case .look: return FlightFilmCopyKey.colorLook.text()
        case .year: return FlightFilmCopyKey.colorYear.text()
        case .cyan: return FlightFilmCopyKey.colorCyan.text()
        case .pink: return FlightFilmCopyKey.colorPink.text()
        case .gold: return FlightFilmCopyKey.colorGold.text()
        case .green: return FlightFilmCopyKey.colorGreen.text()
        case .red: return FlightFilmCopyKey.colorRed.text()
        // White would not show on paper; there it is the ink.
        case .white: return (look == .atlas ? FlightFilmCopyKey.colorBlack : .colorWhite).text()
        }
    }
}

extension FlightFilmOptions.Pace {
    var title: String {
        switch self {
        case .relaxed: return FlightFilmCopyKey.paceRelaxed.text()
        case .standard: return FlightFilmCopyKey.paceStandard.text()
        case .quick: return FlightFilmCopyKey.paceQuick.text()
        }
    }
}

extension FlightFilmOptions.LengthLimit {
    var title: String {
        guard let seconds else { return FlightFilmCopyKey.lengthNone.text() }
        return FlightFilmCopyKey.lengthSeconds.text(["count": YearReviewFormat.count(Int(seconds))])
    }
}

extension FlightFilmOptions.Layout {
    var title: String { (self == .routes ? FlightFilmCopyKey.layoutRoutes : .layoutYear).text() }
}

extension FlightFilmOptions.Camera {
    func title(in layout: FlightFilmOptions.Layout) -> String {
        switch self {
        case .follow: return (layout == .routes ? FlightFilmCopyKey.cameraFrame : .cameraFollow).text()
        case .close: return FlightFilmCopyKey.cameraClose.text()
        case .wide: return FlightFilmCopyKey.cameraWide.text()
        }
    }
}

extension FlightFilmOptions.PlaceNames {
    var title: String {
        switch self {
        case .city: return FlightFilmCopyKey.placeNamesCity.text()
        case .code: return FlightFilmCopyKey.placeNamesCode.text()
        case .both: return FlightFilmCopyKey.placeNamesBoth.text()
        case .none: return FlightFilmCopyKey.placeNamesNone.text()
        }
    }
}

extension FlightFilmOptions.ShortStops {
    var title: String {
        switch self {
        case .hide: return FlightFilmCopyKey.stopoversHide.text()
        case .label: return FlightFilmCopyKey.stopoversLabel.text()
        case .visit: return FlightFilmCopyKey.stopoversVisit.text()
        }
    }
}

extension FlightFilmOptions.PlaceList {
    var title: String {
        switch self {
        case .none: return FlightFilmCopyKey.placeListNone.text()
        case .countries: return FlightFilmCopyKey.placeListCountries.text()
        case .cities: return FlightFilmCopyKey.placeListCities.text()
        case .both: return FlightFilmCopyKey.placeListBoth.text()
        }
    }
}

extension FlightFilmOptions.PlaceListSpot {
    var title: String { (self == .topLeft ? FlightFilmCopyKey.placeListTopLeft : .placeListBottom).text() }
}

extension FlightFilmOptions.Quality {
    var title: String { (self == .hd ? FlightFilmCopyKey.qualityHD : .qualityUHD).text() }
}
