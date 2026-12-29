import SwiftUI
import CoreData
import CoreLocation
import MapKit
import PhotosUI
import UniformTypeIdentifiers
import FuelLogShared

struct AddServiceView: View {
    @Environment(\.managedObjectContext) private var modelContext
    @Environment(\.dismiss) private var dismiss
    @FetchRequest(sortDescriptors: []) private var previousLocationsResults: FetchedResults<GasLocation>
    private var previousLocations: [GasLocation] { Array(previousLocationsResults) }
    
    @ObservedObject var vehicle: Vehicle
    var editingService: ServiceRecord?
    
    @StateObject private var locationManager = CurrentLocationManager()
    @State private var nearbyLocations: [LocationSuggestion] = []
    
    @State private var date: Date = .now
    @State private var locationName: String = ""
    @State private var latitude: Double = 0
    @State private var longitude: Double = 0
    @State private var showingMapPicker = false
    
    @State private var odometerStr: String = ""
    @State private var type: ServiceType = .general
    @State private var costStr: String = ""
    /// Litres/gallons of AdBlue / DEF added (AdBlue top-ups only).
    @State private var volumeStr: String = ""
    /// Did the AdBlue / DEF top-up fill the tank? Needed to measure consumption.
    @State private var filledToFull: Bool = true
    @State private var notes: String = ""
    
    // Receipt Scanning
    @State private var scannedImage: UIImage?
    @State private var pdfData: Data?
    @State private var isScanningReceipt = false
    @State private var isParsingReceipt = false
    @State private var showingScannerUnavailableAlert = false
    @State private var receiptPickerItem: PhotosPickerItem?
    /// Highlights the receipt row while a drag is over it. iPad's multitasking
    /// makes dragging a receipt photo in from Photos a real path, not just the
    /// scan button or the picker.
    @State private var isTargetingReceiptDrop = false

    var locationSuggestions: [LocationSuggestion] {
        LocationSuggestion.ranked(saved: previousLocations, nearby: nearbyLocations, query: locationName, userLocation: locationManager.location)
    }

    /// AdBlue / DEF is only offered for a vehicle that has the switch on (or when
    /// editing a log that already is one, so it never silently changes type).
    private var offeredTypes: [ServiceType] {
        ServiceType.allCases.filter { $0 != .adBlue || vehicle.usesAdBlue || type == .adBlue }
    }

    private var volumeValue: Double? {
        guard let value = Double(volumeStr.decimalNormalized), value > 0 else { return nil }
        return value
    }

    var body: some View {
        Form {
            Section {
                if let scannedImage {
                    ZStack(alignment: .topTrailing) {
                        Image(uiImage: scannedImage)
                            .resizable()
                            .scaledToFit()
                            .frame(maxHeight: 200)
                            .accessibilityLabel("Receipt photo")
                            .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                            .frame(maxWidth: .infinity)

                        Button(action: { self.scannedImage = nil }) {
                            Image(systemName: "xmark.circle.fill")
                                .font(.title)
                                .foregroundColor(.red)
                                .background(Color.white.clipShape(Circle()))
                                .padding(8)
                        }
                        .accessibilityLabel("Remove Receipt")
                    }
                    .onDrop(of: [.image], isTargeted: $isTargetingReceiptDrop) { handleReceiptDrop($0) }
                } else {
                    VStack(spacing: 12) {
                        Button(action: {
                            #if targetEnvironment(simulator)
                            showingScannerUnavailableAlert = true
                            #else
                            isScanningReceipt = true
                            #endif
                        }) {
                            HStack {
                                Image(systemName: "doc.viewfinder")
                                    .font(.title2)
                                    .attachmentIconColumn()
                                Text("Scan Receipt for Auto-Fill")
                                    .fontWeight(.semibold)
                                Spacer()
                                if isParsingReceipt {
                                    ProgressView()
                                }
                            }
                            .padding(.vertical, 6)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .iPhoneOnly()
                        Divider().iPhoneOnly()
                        PhotosPicker(selection: $receiptPickerItem, matching: .images, photoLibrary: .shared()) {
                            HStack {
                                Image(systemName: "photo.on.rectangle")
                                    .font(.title2)
                                    .attachmentIconColumn()
                                Text("Choose Receipt Photo")
                                    .fontWeight(.semibold)
                                Spacer()
                                #if targetEnvironment(macCatalyst)
                                // The scan button that shows this on iPhone is
                                // hidden on the Mac, so the picker carries it.
                                if isParsingReceipt {
                                    ProgressView()
                                }
                                #endif
                            }
                            .padding(.vertical, 6)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                    // A drop target for dragging a receipt in from Photos or Files,
                    // on top of the scan and picker buttons - iPad's multitasking
                    // makes that a real path to expect, not just a phone affordance.
                    .onDrop(of: [.image], isTargeted: $isTargetingReceiptDrop) { handleReceiptDrop($0) }
                }
                PDFAttachmentRow(pdf: $pdfData, title: locationName.isEmpty ? type.displayName : locationName)
            }
            .listRowBackground(isTargetingReceiptDrop ? Color.accentColor.opacity(0.15) : Color(uiColor: .secondarySystemGroupedBackground))
            
            Section("Service Details") {
                DatePicker("Date", selection: $date)
                LocationField(title: "Location", placeholder: "e.g., Jiffy Lube", text: $locationName) { showingMapPicker = true }
                
                if !locationSuggestions.isEmpty {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack {
                            ForEach(locationSuggestions, id: \.self) { sug in
                                Button(action: {
                                    locationName = sug.name
                                    latitude = sug.latitude
                                    longitude = sug.longitude
                                }) {
                                    HStack(spacing: 4) {
                                        Image(systemName: sug.isNearby ? "location.fill" : "clock.arrow.circlepath")
                                        Text(sug.name)
                                    }
                                    .font(.caption.weight(.bold))
                                    .padding(.horizontal, 12)
                                    .padding(.vertical, 6)
                                    .background(Color.accentColor.opacity(0.15))
                                    .foregroundColor(.accentColor)
                                    .clipShape(Capsule())
                                }
                                .buttonStyle(PlainButtonStyle())
                            }
                        }
                    }
                    .listRowInsets(EdgeInsets(top: 4, leading: 16, bottom: 12, trailing: 16))
                }
                
                FormTextField(title: "Odometer (\(vehicle.odometerUnit.displayName))", placeholder: "0.0", text: $odometerStr, keyboardType: .decimalPad)
                Picker("Service Type", selection: $type) { ForEach(offeredTypes) { t in Text(t.displayName).tag(t) } }
                if type == .adBlue {
                    FormTextField(title: "\(AdBlueNaming.name) Added (\(vehicle.fluidUnitLabel))", placeholder: vehicle.fuelUnit == .gallons ? "e.g., 2.5" : "e.g., 10", text: $volumeStr, keyboardType: .decimalPad)
                    Toggle("Topped up to full", isOn: $filledToFull)
                }
                FormTextField(title: "Total Cost", placeholder: "0.00", text: $costStr, keyboardType: .decimalPad)
            }
            Section("Notes & Description") { TextEditor(text: $notes).frame(minHeight: 80) }
        }
        .formTitle(editingService == nil ? Text("Log Service") : Text("Edit Service"))
        .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }; ToolbarItem(placement: .confirmationAction) { Button("Save") { saveService() }.disabled(odometerStr.isEmpty || costStr.isEmpty || (type == .adBlue && volumeValue == nil)) } }
        .sheet(isPresented: $showingMapPicker) { NavigationStack { LocationPickerView(latitude: $latitude, longitude: $longitude, locationName: $locationName) } }
        .fullScreenCover(isPresented: $isScanningReceipt) {
            DocumentScanner(scannedImage: $scannedImage)
                .ignoresSafeArea()
        }
        .alert("Scanner Unavailable", isPresented: $showingScannerUnavailableAlert) {
            Button("OK", role: .cancel) {}
        } message: {
            Text("Receipt scanning requires a physical device with a camera. It isn't available in the Simulator.")
        }
        .onChange(of: scannedImage) { _, newImage in
            guard let newImage = newImage else { return }
            isParsingReceipt = true
            ReceiptParser.parse(image: newImage, isFuel: false) { t, _, _, _ in
                Task { @MainActor in
                    if let t, costStr.isEmpty { costStr = String(format: "%.2f", t) }
                    isParsingReceipt = false
                }
            }
        }
        .onChange(of: receiptPickerItem) { _, newItem in
            Task {
                if let data = try? await newItem?.loadTransferable(type: Data.self), let image = UIImage(data: data) {
                    await MainActor.run { scannedImage = image }
                }
                receiptPickerItem = nil
            }
        }
        .onAppear {
            if let s = editingService { 
                date = s.date; locationName = s.location?.name ?? ""; latitude = s.location?.latitude ?? 0; longitude = s.location?.longitude ?? 0; odometerStr = vehicle.dashboardOdometer(s.odometer, on: s.date)?.odometerString ?? ""; type = s.type; costStr = String(format: "%.2f", s.cost); notes = s.notes
                if let v = s.volume { volumeStr = "\(v)" }
                filledToFull = s.filledToFull ?? true
                pdfData = s.pdfData
                if let rData = s.receiptData { scannedImage = UIImage(data: rData) }
            } else if let lastOdo = vehicle.dashboardOdometer(vehicle.lastOdometer, on: date) { 
                odometerStr = lastOdo.odometerString 
            } 
            
            locationManager.onLocationUpdate = { loc in
                self.searchNearbyServices(center: loc.coordinate)
            }
            locationManager.requestLocation()
        }
    }
    
    /// Accepts an image dragged in from Photos, Files, or another app's window.
    /// Loading is async since NSItemProvider always is, but the drop itself is
    /// accepted synchronously so the drag doesn't visually bounce back.
    private func handleReceiptDrop(_ providers: [NSItemProvider]) -> Bool {
        guard let provider = providers.first, provider.canLoadObject(ofClass: UIImage.self) else { return false }
        _ = provider.loadObject(ofClass: UIImage.self) { image, _ in
            guard let uiImage = image as? UIImage else { return }
            DispatchQueue.main.async { scannedImage = uiImage }
        }
        return true
    }

    private func saveService() {
        let odo = vehicle.totalOdometer(Double(odometerStr.odometerNormalized), on: date) ?? 0, cost = Double(costStr.decimalNormalized) ?? 0, finalLocationName = locationName.trimmingCharacters(in: .whitespacesAndNewlines)
        let finalReceiptData = scannedImage?.jpegData(compressionQuality: 0.7)
        
        if let s = editingService {
            s.date = date; s.odometer = odo; s.type = type; s.cost = cost; s.notes = notes; s.receiptData = finalReceiptData; s.pdfData = pdfData
            s.volume = type == .adBlue ? volumeValue : nil
            s.filledToFull = type == .adBlue ? filledToFull : nil
            // Re-point rather than rename: GasLocation is shared, so editing it
            // in place renamed every other log at the same place.
            s.location = resolveLocation(named: finalLocationName, latitude: latitude, longitude: longitude)
        } else {
            let newLoc = resolveLocation(named: finalLocationName, latitude: latitude, longitude: longitude)
            let newService = ServiceRecord(date: date, odometer: odo, type: type, cost: cost, notes: notes, vehicle: vehicle, location: newLoc, receiptData: finalReceiptData, volume: type == .adBlue ? volumeValue : nil, filledToFull: type == .adBlue ? filledToFull : nil)
            newService.pdfData = pdfData
            modelContext.insert(newService)
            if vehicle.services == nil { vehicle.services = [] }
            vehicle.services?.append(newService)
            IntentDonations.serviceLogged(newService, vehicle: vehicle)
        }
        
        // Force UI update
        let temp = vehicle.fuelUnitRaw
        vehicle.fuelUnitRaw = ""
        vehicle.fuelUnitRaw = temp
        
        try? modelContext.save()
        if UserDefaults.standard.bool(forKey: "smartRemindersEnabled") {
            SmartRemindersManager.shared.updateReminders(for: vehicle)
        }
        Haptics.success()
        dismiss()
    }
    
    private func searchNearbyServices(center: CLLocationCoordinate2D) {
        let queries = ["AAA", "Walmart Auto Care Center", "America's Tire", "Auto Repair", "Tire Shop", "Oil Change"]
        searchNearby(queries: queries, center: center)
    }

    private func searchNearby(queries: [String], center: CLLocationCoordinate2D) {
        let region = MKCoordinateRegion(center: center, latitudinalMeters: 5000, longitudinalMeters: 5000)
        let lock = NSLock()
        var results: [LocationSuggestion] = []
        var seen = Set<String>()
        let group = DispatchGroup()
        
        for query in queries {
            group.enter()
            let request = MKLocalSearch.Request()
            request.naturalLanguageQuery = query
            request.region = region
            MKLocalSearch(request: request).start { response, _ in
                defer { group.leave() }
                guard let items = response?.mapItems else { return }
                for item in items {
                    guard let name = item.name else { continue }
                    lock.lock()
                    defer { lock.unlock() }
                    if seen.insert(name.localizedLowercase).inserted {
                        results.append(LocationSuggestion(name: name, latitude: item.placemark.coordinate.latitude, longitude: item.placemark.coordinate.longitude, isNearby: true))
                    }
                }
            }
        }
        
        group.notify(queue: .main) {
            self.nearbyLocations = results
        }
    }

    private func resolveLocation(named name: String, latitude: Double, longitude: Double) -> GasLocation? {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty || latitude != 0 else { return nil }
        // Only stations in the vehicle's share zone; see FamilySharing.
        let candidates = FamilySharing.shared.compatibleLocations(for: vehicle, from: (try? modelContext.fetch(GasLocation.self)) ?? [])
        if let existing = GasLocation.matching(name: trimmed, latitude: latitude, longitude: longitude, in: candidates) { return existing }
        let loc = GasLocation(name: trimmed, latitude: latitude, longitude: longitude)
        modelContext.insert(loc, alongside: vehicle)
        return loc
    }
}
