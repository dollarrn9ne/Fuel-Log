//
//  FuelLogSiriEvaluationTests.swift
//  Fuel LogUITests
//
//  How Siri (iOS 27.3) uses Fuel Log's tools and App Skills. Runs only on a
//  physical device with Apple Intelligence on, never a simulator.
//
//  Before each run: the device has a plug-in hybrid called "Siri Test" (miles,
//  no history) and the app has been launched once so it's indexed. Logging
//  scenarios add real entries to that car and nothing deletes them, so delete
//  and re-create "Siri Test" between runs (a second run would also find its
//  Tire Rotation schedule and ask to confirm the change).
//
//  The suite is serialized and later scenarios use earlier ones' data: the
//  question and trip-cost scenarios need the two fill-ups logged first.
//

// The framework ships in the device SDK only; without this guard the UI test
// target fails to build for a simulator and takes every unit test run with it.
#if canImport(SiriEvaluations)
import SiriEvaluations
import Testing

struct FuelLogEvaluation: Evaluation {
    let name: String
    let dataset: SiriScenarioLoader

    func subject(from sample: SiriScenario) async throws -> SiriScenarioSubject {
        try await SiriService.run(scenario: sample)
    }

    var evaluators: Evaluators {
        SiriExpectationEvaluator()
    }

    func aggregateMetrics(using aggregator: inout MetricsAggregator) {
        Self.computeSiriMetrics(into: &aggregator)
    }
}

@Suite("Fuel Log - Siri", .serialized)
struct FuelLogSiriEvaluationTests {
    static let appDefinitions = IntentDefinitions(bundleIdentifier: "Motosung.Fuel-Log")

    // Siri tools
    static let logFillUpIntent = appDefinitions.intents["LogFillUpToolIntent"]
    static let logChargeIntent = appDefinitions.intents["LogChargeToolIntent"]
    static let logServiceIntent = appDefinitions.intents["LogServiceToolIntent"]
    static let chargingSessionIntent = appDefinitions.intents["ChargingSessionToolIntent"]
    static let getFuelSpendIntent = appDefinitions.intents["GetFuelSpendIntent"]
    static let getFuelEconomyIntent = appDefinitions.intents["GetFuelEconomyIntent"]
    static let getLastFillUpIntent = appDefinitions.intents["GetLastFillUpIntent"]
    static let getVehicleStatusIntent = appDefinitions.intents["GetVehicleStatusIntent"]
    static let openVehicleIntent = appDefinitions.intents["OpenVehicleIntent"]
    static let askFuelLogIntent = appDefinitions.intents["AskFuelLogIntent"]
    static let setMaintenanceScheduleIntent = appDefinitions.intents["SetMaintenanceScheduleIntent"]
    static let getMaintenanceSchedulesIntent = appDefinitions.intents["GetMaintenanceSchedulesIntent"]
    static let estimateTripCostIntent = appDefinitions.intents["EstimateTripCostIntent"]

    // The Shortcuts-only versions: no longer tools, so Siri must never pick them.
    static let logFuelIntent = appDefinitions.intents["LogFuelIntent"]
    static let logChargeShortcutIntent = appDefinitions.intents["LogChargeIntent"]
    static let logServiceShortcutIntent = appDefinitions.intents["LogServiceIntent"]

    static let vehicleEntity = appDefinitions.entities["VehicleEntity"]
    static let fillUpDetails = appDefinitions.entities["FuelFillUpDetails"]
    static let chargeDetails = appDefinitions.entities["ChargeDetails"]
    static let serviceDetails = appDefinitions.entities["ServiceVisitDetails"]
    static let scheduleDetails = appDefinitions.entities["MaintenanceScheduleDetails"]

    static let reportPeriodEnum = appDefinitions.enums["ReportPeriod"]
    static let chargingActionEnum = appDefinitions.enums["ChargingAction"]

    static let logFillUpSkill = appDefinitions.skills["log-fill-up"]
    static let evChargingSkill = appDefinitions.skills["ev-charging"]
    static let maintenanceSkill = appDefinitions.skills["vehicle-maintenance"]

    static let siriTestCar = vehicleEntity.expect(name: .equals("Siri Test"))

    // MARK: - Logging

    static let firstFillUp = SiriScenario {
        UserTurn("In Fuel Log, log 11.2 gallons at 3.49 a gallon for my Siri Test car, odometer 1,000") {
            Calls {
                logFillUpIntent
                    .expect(vehicle: vehicleEntity, fillUp: fillUpDetails)
                    .result(.contains("Siri Test"))
            }
            Calls(.disallowed) { logChargeIntent; logFuelIntent }
            Finds { siriTestCar }
        }
    } expectation: {
        Loads(.required) { logFillUpSkill }
    }

    static let secondFillUp = SiriScenario {
        UserTurn("I just filled up the Siri Test car in Fuel Log: 10 gallons at 3.59, odometer 1,300") {
            Calls {
                logFillUpIntent
                    .expect(vehicle: vehicleEntity, fillUp: fillUpDetails)
                    .result(.contains("Siri Test"))
            }
            Calls(.disallowed) { logChargeIntent; logFuelIntent }
            Finds { siriTestCar }
        }
    } expectation: {
        Loads(.required) { logFillUpSkill }
    }

    static let pastCharge = SiriScenario {
        UserTurn("In Fuel Log, log a 30 kWh charge at 15 cents per kWh on a DC fast charger for Siri Test") {
            Calls {
                logChargeIntent
                    .expect(vehicle: vehicleEntity, charge: chargeDetails)
                    .result(.contains("Siri Test"))
            }
            Calls(.disallowed) { logFillUpIntent; chargingSessionIntent; logChargeShortcutIntent }
            Finds { siriTestCar }
        }
    } expectation: {
        Loads(.required) { evChargingSkill }
    }

    static let oilChange = SiriScenario {
        UserTurn("In Fuel Log, log an oil change for Siri Test that cost 79.99 at 1,350 miles") {
            Calls {
                logServiceIntent
                    .expect(vehicle: vehicleEntity, service: serviceDetails)
                    .result(.contains("Siri Test"))
            }
            Calls(.disallowed) { logFillUpIntent; logChargeIntent; logServiceShortcutIntent; setMaintenanceScheduleIntent }
            Finds { siriTestCar }
        }
    } expectation: {
        Loads(.required) { maintenanceSkill }
    }

    static let loggingEvaluation = FuelLogEvaluation(
        name: "Fuel Log - Logging fill-ups, charges and services",
        dataset: SiriScenarioLoader { firstFillUp; secondFillUp; pastCharge; oilChange }
    )

    @Test("Siri logs fill-ups, charges and services with the right tool", .evaluates(loggingEvaluation))
    func logsEntries() {
        let result = EvaluationContext.current.result
        #expect(result.aggregateValue(.mean(of: .intentsAllPass)) == 1.0)
        #expect(result.aggregateValue(.mean(of: .foundEntitiesAllPass)) == 1.0)
        #expect(result.aggregateValue(.mean(of: .skillsLoadedAllPass)) == 1.0)
    }

    // MARK: - Questions (use the fill-ups logged above)

    static let spendThisMonth = SiriScenario {
        UserTurn("How much have I spent on fuel this month for Siri Test in Fuel Log?") {
            Calls {
                getFuelSpendIntent.expect(vehicle: vehicleEntity, period: reportPeriodEnum.makeCase("thisMonth"))
            }
            Finds { siriTestCar }
        }
    }

    static let fuelEconomy = SiriScenario {
        UserTurn("What's the gas mileage on the Siri Test car in Fuel Log?") {
            Calls { getFuelEconomyIntent.expect(vehicle: vehicleEntity) }
            Finds { siriTestCar }
        }
    }

    static let lastFillUp = SiriScenario {
        UserTurn("When did I last fill up Siri Test in Fuel Log?") {
            Calls { getLastFillUpIntent.expect(vehicle: vehicleEntity) }
            Finds { siriTestCar }
        }
    }

    static let vehicleStatus = SiriScenario {
        UserTurn("What's the status of the Siri Test car in Fuel Log?") {
            Calls { getVehicleStatusIntent.expect(vehicle: vehicleEntity) }
            Finds { siriTestCar }
        }
    }

    static let tripCost = SiriScenario {
        UserTurn("In Fuel Log, how much would a 200 mile trip cost in Siri Test?") {
            Calls {
                estimateTripCostIntent
                    .expect(vehicle: vehicleEntity, distance: .matches(#Predicate<Double> { $0 == 200 }, requirement: "is 200"))
                    .result(.notNil)
            }
            Calls(.disallowed) { askFuelLogIntent }
            Finds { siriTestCar }
        }
    }

    static let openEndedQuestion = SiriScenario {
        UserTurn("Ask Fuel Log which gas station is cheapest") {
            Calls { askFuelLogIntent.expect(question: .contains(regex: "(?i)cheap")) }
        }
    }

    static let questionsEvaluation = FuelLogEvaluation(
        name: "Fuel Log - Questions about a vehicle",
        dataset: SiriScenarioLoader { spendThisMonth; fuelEconomy; lastFillUp; vehicleStatus; tripCost; openEndedQuestion }
    )

    @Test("Siri answers questions with the matching tool", .evaluates(questionsEvaluation))
    func answersQuestions() {
        let result = EvaluationContext.current.result
        #expect(result.aggregateValue(.mean(of: .intentsAllPass)) == 1.0)
        #expect(result.aggregateValue(.mean(of: .foundEntitiesAllPass)) == 1.0)
    }

    // MARK: - Maintenance schedules

    static let setSchedule = SiriScenario {
        UserTurn("In Fuel Log, remind me to rotate the tires on Siri Test every 7,500 miles") {
            Calls {
                setMaintenanceScheduleIntent
                    .expect(vehicle: vehicleEntity, schedule: scheduleDetails)
                    .result(scheduleDetails.expect(name: .contains(regex: "(?i)tire")))
            }
            Calls(.disallowed) { logServiceIntent }
            Finds { siriTestCar }
        }
    } expectation: {
        Loads(.required) { maintenanceSkill }
    }

    static let listSchedules = SiriScenario {
        // "When is maintenance due" is answered by Get Vehicle Status by design;
        // the full list is what Get Maintenance Schedules is for.
        UserTurn("List all the maintenance schedules for Siri Test in Fuel Log") {
            Calls { getMaintenanceSchedulesIntent.expect(vehicle: vehicleEntity) }
            Calls(.disallowed) { setMaintenanceScheduleIntent; logServiceIntent }
            Finds { siriTestCar }
        }
    } expectation: {
        Loads(.preferred) { maintenanceSkill }
    }

    static let maintenanceEvaluation = FuelLogEvaluation(
        name: "Fuel Log - Maintenance schedules",
        dataset: SiriScenarioLoader { setSchedule; listSchedules }
    )

    @Test("Siri sets and reads maintenance schedules", .evaluates(maintenanceEvaluation))
    func handlesSchedules() {
        let result = EvaluationContext.current.result
        #expect(result.aggregateValue(.mean(of: .intentsAllPass)) == 1.0)
        #expect(result.aggregateValue(.mean(of: .skillsLoadedAllPass)) == 1.0)
    }

    // MARK: - Charging session (opens the app)

    static let chargingSession = SiriScenario {
        UserTurn("In Fuel Log, start charging the Siri Test car at home") {
            Calls {
                chargingSessionIntent.expect(action: chargingActionEnum.makeCase("start"), vehicle: vehicleEntity)
            }
            Calls(.disallowed) { logChargeIntent }
        }
        UserTurn("Stop charging in Fuel Log") {
            Calls { chargingSessionIntent.expect(action: chargingActionEnum.makeCase("stop")) }
            // The skill says stopping already opens the charge ready to save.
            Calls(.disallowed) { logChargeIntent }
        }
    } expectation: {
        Loads(.required) { evChargingSkill }
    }

    static let openCar = SiriScenario {
        UserTurn("Open the Siri Test car in Fuel Log") {
            Calls { openVehicleIntent.expect(target: vehicleEntity) }
            Finds { siriTestCar }
        }
    }

    static let appEvaluation = FuelLogEvaluation(
        name: "Fuel Log - Charging session and opening a vehicle",
        dataset: SiriScenarioLoader { chargingSession; openCar }
    )

    @Test("Siri runs the charging session and opens a vehicle", .evaluates(appEvaluation))
    func runsChargingSession() {
        let result = EvaluationContext.current.result
        #expect(result.aggregateValue(.mean(of: .intentsAllPass)) == 1.0)
        #expect(result.aggregateValue(.mean(of: .skillsLoadedAllPass)) == 1.0)
    }
}
#endif
