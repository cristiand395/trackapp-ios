//
//  ExportSnapshot.swift
//  TrackApp-IOS
//
//  Forma del JSON que escribe `DataExporter`: lo que guarda la app (SwiftData),
//  las series de Salud y lo que calcula el motor de objetivo en el momento de
//  exportar. Pensado para leerse fuera de la app (Mac, Claude), así que usa
//  nombres legibles y no depende de las columnas internas de SwiftData.
//
//  Si cambia la forma de forma incompatible, sube `DataExporter.schemaVersion`.
//

import Foundation

struct ExportSnapshot: Codable {
    var schemaVersion: Int
    var exportedAt: Date
    var timeZone: String
    var app: AppInfo
    var notes: [String]
    var profile: Profile?
    var engine: Engine?
    var health: Health?
    /// Motivo si no se pudo leer Salud (sin permiso, iPhone bloqueado…).
    var healthError: String?
    var foodLogs: [Food]
    var savedMeals: [Saved]
    var pantry: [String]
    var workouts: [WorkoutDTO]
    /// Rutinas guardadas (bloques y superseries), las que se mandan al Apple Watch.
    var routines: [SavedRoutine]?
    /// Rutinas guiadas editables (escalera, series o tiempo por ejercicio) y consejos editados.
    var guidedRoutines: [GuidedRoutine]?
    var exerciseTips: [String: [String]]?
    /// Solo ejercicios creados o editados a mano; el banco precargado vive en el código.
    var customExercises: [Exercise]
    var supplements: [SupplementDTO]
    var supplementIntakes: [Intake]
    var labPanels: [Lab]
    var skinDays: [SkinDay]
    var skinRoutine: [SkinStep]
    /// Biblioteca de productos de piel; skinRoutine[].options[].productID apunta aquí.
    var skinProducts: [SkinProductDTO]?
    /// Días marcados como "faltan comidas": no cuentan para estimar el gasto.
    var incompleteDays: [String]

    struct AppInfo: Codable {
        var version: String
        var build: String
        var signatureExpiresAt: Date?
    }

    // MARK: - Perfil

    struct Profile: Codable {
        var goalKcal: Int?
        var goalProteinG: Int?
        var goalBodyFatPct: Int?
        var goalWeightKg: Double?
        var goalDate: Date?
        var goalsUpdatedAt: Date?
        var heightCm: Double?
        var neckCm: Double?
        var hipCm: Double?
        var preferredFoods: String?
        var avoidedFoods: String?
        var personalContext: String?
        var scienceContext: String?

        init(_ p: UserProfile) {
            goalKcal = p.goalKcal; goalProteinG = p.goalProteinG; goalBodyFatPct = p.goalBodyFatPct
            goalWeightKg = p.goalWeightKg; goalDate = p.goalDate; goalsUpdatedAt = p.goalsUpdatedAt
            heightCm = p.heightCm; neckCm = p.neckCm; hipCm = p.hipCm
            preferredFoods = p.preferredFoods; avoidedFoods = p.avoidedFoods
            personalContext = p.personalContext; scienceContext = p.scienceContext
        }
    }

    // MARK: - Motor de objetivo (calculado al exportar)

    struct Engine: Codable {
        var weightKg: Double?
        var biaFatPct: Double?
        var navyFatPct: Double?
        var workingFatPct: Double?
        var healthTDEE: Int?
        var waist: Waist
        var composition: Composition
        var coverage: Coverage
        /// Pesajes dentro de la ventana del adaptativo (28 días cerrados).
        var weighInsInWindow: Int
        var maintenance: Maintenance?
        var target: Target?

        struct Waist: Codable {
            var currentCm: Double?
            var changeCm: Double?
            var cmPerWeek: Double?
            var points: Int
            var spanDays: Int
        }
        struct Composition: Codable {
            var status: String
            var points: Int
            var spanDays: Int
            var weightChangeKg: Double?
            var fatMassChangeKg: Double?
            var leanMassChangeKg: Double?
        }
        struct Coverage: Codable {
            var loggedDays: Int
            var effectiveDays: Int
            var completeness: Double
        }
        struct Maintenance: Codable {
            var kcal: Int
            var bmr: Int
            var floorKcal: Int
            var source: String
            var raisedToFloor: Bool
            var stepShiftKcal: Int?
            var adaptive: Adaptive?
        }
        struct Adaptive: Codable {
            var maintenanceKcal: Int
            var avgIntakeKcal: Int
            var weeklyRateKg: Double
            var loggedDays: Int
            var completeness: Double
            var nonFatGainIgnored: Bool
            /// Días registrados a medias, fuera de la ingesta media (no de la cobertura).
            var partialDaysIgnored: Int?
            var windowStart: Date
            /// 28 = ventana estándar; 84 = ventana larga (registro a rachas).
            var windowDays: Int
        }
        struct Target: Codable {
            var kcal: Int
            var proteinG: Int
            var fiberG: Int
            var maintenanceKcal: Int
            var balanceKcal: Int
            var mode: String
            var targetRateKgPerWeek: Double
            var waistTrimmed: Bool
            var dateCapped: Bool
            var weeksNeeded: Double?
            var reason: String
        }
    }

    // MARK: - Salud

    struct Health: Codable {
        var daysBack: Int
        /// Un registro por día con algún dato. Los ceros de Salud se exportan como null.
        var daily: [Day]
        var weighIns: [WeighInDTO]
        var waist: [WaistDTO]
        var bloodPressure: [BP]
        /// Todos los entrenos de Salud (también caminatas, carreras…), no solo
        /// los que se importan como sesiones de Entreno.
        var workouts: [HealthWorkout]
        /// Noches armadas con las fases (pestaña Sueño), con su puntuación y sus
        /// constantes nocturnas. Sin los tramos de cada fase: están en Supabase.
        var sleepNights: [SleepNightDTO]?

        struct SleepNightDTO: Codable {
            var night: SleepNight
            var score: SleepScore
            var vitals: NightVitals?
        }

        struct Day: Codable {
            var date: String
            var steps: Int?
            var activeKcal: Int?
            var restingKcal: Int?
            var sleepMinutes: Int?
            var sleepSegments: Int?
            var restingHR: Int?
            var hrvMs: Double?
        }
        struct WeighInDTO: Codable {
            var date: Date
            var weightKg: Double
            var bodyFatPct: Double?
            /// Salud guarda el peso en Float: sin redondear sale 65.69999694824219.
            init(date: Date, weightKg: Double, bodyFatPct: Double?) {
                self.date = date
                self.weightKg = (weightKg * 100).rounded() / 100
                self.bodyFatPct = bodyFatPct.map { ($0 * 10).rounded() / 10 }
            }
        }
        struct WaistDTO: Codable { var date: Date; var cm: Double }
        struct BP: Codable { var date: Date; var systolic: Int; var diastolic: Int }
        struct HealthWorkout: Codable {
            var id: UUID
            var activity: String
            var start: Date
            var end: Date
            var durationMin: Int
            var activeKcal: Int?
            var avgHeartRate: Int?
            var maxHeartRate: Int?
            var source: String
        }
    }

    // MARK: - SwiftData

    struct Food: Codable {
        var id: UUID
        var loggedAt: Date
        var description: String
        var kcal: Int
        var proteinG: Double
        var carbsG: Double
        var fatG: Double
        var fiberG: Double
        var source: String
        var breakdown: [FoodBreakdownItem]?

        init(_ f: FoodLog) {
            id = f.id; loggedAt = f.loggedAt; description = f.foodDescription
            kcal = f.kcal; proteinG = f.proteinG; carbsG = f.carbsG; fatG = f.fatG; fiberG = f.fiberG
            source = f.sourceRaw; breakdown = f.breakdown
        }
    }

    struct Saved: Codable {
        var name: String
        var kind: String
        var kcal: Int
        var proteinG: Double
        var carbsG: Double
        var fatG: Double
        var fiberG: Double
        var breakdown: [FoodBreakdownItem]?
        var timesUsed: Int
        var lastUsedAt: Date?
        var isStaple: Bool
        var isQuickAction: Bool
        var packageG: Int
        var maxPerDayG: Int
        var steps: String
        var brand: String?
        var store: String?
        var productURL: String?
        var imageURL: String?
        var ingredients: String?
        var portions: [FoodPortion]?
        /// Horario sugerido de las recetas (opcionales: exportaciones antiguas no los traen).
        var slot: String?
        var suggestedTime: String?
        var prepNight: Bool?
        var photoPath: String?

        init(_ m: SavedMeal) {
            name = m.name; kind = m.kindRaw; kcal = m.kcal
            proteinG = m.proteinG; carbsG = m.carbsG; fatG = m.fatG; fiberG = m.fiberG
            breakdown = m.breakdown; timesUsed = m.timesUsed; lastUsedAt = m.lastUsedAt
            isStaple = m.isStaple; isQuickAction = m.isQuickAction
            packageG = m.packageG; maxPerDayG = m.maxPerDayG; steps = m.steps
            brand = m.brand; store = m.store; productURL = m.productURL
            imageURL = m.imageURL; ingredients = m.ingredients; portions = m.portions
            slot = m.slot; suggestedTime = m.suggestedTime; prepNight = m.prepNight; photoPath = m.photoPath
        }
    }

    struct WorkoutDTO: Codable {
        var id: UUID
        var date: Date
        var name: String
        var kind: String
        var durationMin: Int?
        var intensity: String?
        var areas: [String]
        var notes: String?
        var sets: [SetDTO]
        /// Datos del Apple Watch si la sesión viene de él o se fusionó con él.
        var healthKitID: UUID?
        var watchActivity: String?
        var activeKcal: Int?
        var avgHeartRate: Int?
        var maxHeartRate: Int?
        /// Marcas de la clase (AMRAP, por tiempo…).
        var classResults: [ClassResult]?

        init(_ w: Workout) {
            id = w.id; date = w.date; name = w.name; kind = w.kindRaw
            durationMin = w.durationMin; intensity = w.intensity; areas = w.areas; notes = w.notes
            sets = w.sets.sorted { $0.order < $1.order }.map { SetDTO($0) }
            healthKitID = w.healthKitID; watchActivity = w.watchActivity
            activeKcal = w.activeKcal; avgHeartRate = w.avgHeartRate; maxHeartRate = w.maxHeartRate
            let results = w.classResults
            classResults = results.isEmpty ? nil : results
        }
    }

    struct SetDTO: Codable {
        var order: Int
        var exerciseID: UUID
        var exerciseName: String
        var weightKg: Double?
        var reps: Int?
        var holdSeconds: Int?
        var rir: Int?
        var isWarmup: Bool
        var tempo: [Int?]
        var eccentricMode: String
        var supersetGroup: String?
        var plannedRestSeconds: Int?
        var restSeconds: Int?
        /// Método de la serie (escalera, piramide, restPause, drop); nil = normal.
        var setStyle: String?

        init(_ s: WorkoutSetEntry) {
            order = s.order; exerciseID = s.exerciseID; exerciseName = s.exerciseName
            weightKg = s.weightKg; reps = s.reps; holdSeconds = s.holdSeconds; rir = s.rir
            isWarmup = s.isWarmup
            tempo = [s.tempoEccentric, s.tempoPauseBottom, s.tempoConcentric, s.tempoPauseTop]
            eccentricMode = s.eccentricModeRaw; supersetGroup = s.supersetGroup
            plannedRestSeconds = s.plannedRestSeconds; restSeconds = s.restSeconds; setStyle = s.setStyleRaw
        }
    }

    struct Exercise: Codable {
        var id: UUID
        var name: String
        var aliases: [String]
        var kind: String
        var equipment: String
        var muscles: [String]
        var musclePcts: [Int]
        var family: String?
        var isCompound: Bool
        var incrementKg: Double
        var notes: String?
        var seedID: String?
        var userEdited: Bool

        init(_ e: GymExercise) {
            id = e.id; name = e.name; aliases = e.aliases; kind = e.kindRaw; equipment = e.equipmentRaw
            muscles = e.involvementMusclesRaw; musclePcts = e.involvementPcts; family = e.family
            isCompound = e.isCompound; incrementKg = e.incrementKg; notes = e.notes
            seedID = e.seedID; userEdited = e.userEdited
        }
    }

    struct SupplementDTO: Codable {
        var id: UUID
        var name: String
        var dose: String
        var time: String
        var cadence: String
        var active: Bool
        var purpose: String
        var note: String?
        var createdAt: Date

        init(_ s: Supplement) {
            id = s.id; name = s.name; dose = s.dose; time = s.timeRaw; cadence = s.cadenceRaw
            active = s.active; purpose = s.purpose; note = s.note; createdAt = s.createdAt
        }
    }

    struct Intake: Codable {
        var supplementID: UUID
        var day: String
        var takenAt: Date

        init(_ i: SupplementIntake) {
            supplementID = i.supplementID; day = i.dayKey; takenAt = i.takenAt
        }
    }

    struct Lab: Codable {
        var date: Date
        var source: String
        var fasting: Bool
        var trainedWithin72h: Bool
        var weightKg: Double?
        var heightCm: Double?
        var waistCm: Double?
        var systolic: Int?
        var diastolic: Int?
        var restingHR: Int?
        var note: String?
        var results: [LabResult]

        init(_ l: LabPanel) {
            date = l.date; source = l.source; fasting = l.fasting; trainedWithin72h = l.trainedWithin72h
            weightKg = l.weightKg; heightCm = l.heightCm; waistCm = l.waistCm
            systolic = l.systolic; diastolic = l.diastolic; restingHR = l.restingHR
            note = l.note; results = l.results
        }
    }

    struct SkinDay: Codable {
        var day: String
        var tone: Int?
        var oiliness: Int?
        var irritation: Int?
        var activeLesions: Int?
        var amDone: Bool
        var pmDone: Bool
        var sunscreenApplied: Bool
        var sunscreenReapplied: Int
        var notes: String?
        var applied: [SkinApplication]

        init(_ s: SkinDayLog) {
            day = s.day; tone = s.tone; oiliness = s.oiliness; irritation = s.irritation
            activeLesions = s.activeLesions; amDone = s.amDone; pmDone = s.pmDone
            sunscreenApplied = s.sunscreenApplied; sunscreenReapplied = s.sunscreenReapplied
            notes = s.notes; applied = s.applied
        }
    }

    struct SkinStep: Codable {
        var zone: String
        var time: String
        var order: Int
        var stepName: String
        var product: String
        var cadence: String
        var spotOnly: Bool
        var enabled: Bool
        var options: [ProductOption]

        init(_ s: SkinRoutineStep) {
            zone = s.zoneRaw; time = s.timeRaw; order = s.order; stepName = s.stepName
            product = s.product; cadence = s.cadenceRaw; spotOnly = s.spotOnly
            enabled = s.enabled; options = s.options
        }
    }

    struct SkinProductDTO: Codable {
        var id: UUID
        var name: String
        var brand: String
        var store: String
        var productURL: String
        var imageURL: String
        var details: String
        var actives: String
        var ingredients: String
        var owned: Bool

        init(_ p: SkinProduct) {
            id = p.id; name = p.name; brand = p.brand; store = p.store; productURL = p.productURL
            imageURL = p.imageURL; details = p.details; actives = p.actives
            ingredients = p.ingredients; owned = p.owned
        }
    }
}
