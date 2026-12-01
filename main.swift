import AppKit
import QuartzCore

// MARK: - World

/// Layout of the little town, in points. The street runs left → right:
/// lake + dock | home + parking | diner | school | office | road out of town.
enum World {
    static let streetLength = 640.0
    static let lakeEdge = 100.0         // water to the left of this
    static let dockEnd = 46.0
    static let fishingSpot = 56.0
    static let yard = 124.0
    static let homeDoor = 152.0
    static let parking = 192.0          // where the car's center is when parked
    static let dinerDoor = 274.0
    static let schoolDoor = 380.0
    static let officeDoor = 486.0
    static let walkSpeed = 1800.0       // points per in-game hour = 30 pt per real second
    static let carSpeed = 5400.0
    static let roadSpeed = 2400.0       // how fast the highway scrolls while driving
}

/// The places the character can be. Buildings have an inside with a door.
enum Place: String, Codable {
    case street, house, office, diner, school, road

    /// Where the door is inside the room.
    var doorX: Double {
        switch self {
        case .house: return 138
        case .office, .diner, .school: return 12
        case .street, .road: return 0
        }
    }

    /// Where the building's door is on the street (for the road: where the street ends).
    var streetDoorX: Double {
        switch self {
        case .house: return World.homeDoor
        case .office: return World.officeDoor
        case .diner: return World.dinerDoor
        case .school: return World.schoolDoor
        case .road: return World.streetLength
        case .street: return 0
        }
    }
}

// MARK: - Simulation

/// What the character wants to do. Buttons pick one; the character walks there first.
/// Rates are per in-game hour and apply only once they're at the spot.
enum Activity: String, Codable, CaseIterable {
    case home, work, study, drive, fish, eat, sleep

    var title: String {
        switch self {
        case .home: return "Relaxing at home"
        case .work: return "Working"
        case .study: return "Studying"
        case .drive: return "Driving"
        case .fish: return "Fishing"
        case .eat: return "Eating"
        case .sleep: return "Sleeping"
        }
    }

    var headingTitle: String {
        switch self {
        case .home: return "Walking home"
        case .work: return "Walking to work"
        case .study: return "Walking to school"
        case .drive: return "Walking to the car"
        case .fish: return "Walking to the lake"
        case .eat: return "Walking to the diner"
        case .sleep: return "Going to bed"
        }
    }

    var energyRate: Double {
        switch self {
        case .home: return -1
        case .work: return -6
        case .study: return -5
        case .drive, .fish: return -3
        case .eat: return 30
        case .sleep: return 12.5
        }
    }

    var happinessRate: Double {
        switch self {
        case .home: return -1
        case .work: return -4
        case .study: return -3
        case .drive: return 10
        case .fish: return 6
        case .eat: return 8
        case .sleep: return 1
        }
    }
}

enum LifeEvent {
    case tooTired, wokeUp, bedtime, shiftOver, mealDone, cantAffordMeal, outOfGas
    case graduated, outOfTuition

    var text: String {
        switch self {
        case .tooTired: return "Too tired, going to bed"
        case .wokeUp: return "Good morning!"
        case .bedtime: return "Bedtime"
        case .shiftOver: return "Shift over, heading home"
        case .mealDone: return "Yum! Heading home"
        case .cantAffordMeal: return "Can't afford a meal"
        case .outOfGas: return "Out of gas money, driving home"
        case .graduated: return "Graduated! Office job unlocked"
        case .outOfTuition: return "Out of tuition money"
        }
    }
}

/// The whole game state. Time is driven by the real clock, so the simulation (including
/// walking around town) catches up after the app was closed or the Mac was asleep.
struct Life: Codable {
    static let secondsPerGameHour = 60.0    // 1 real minute = 1 in-game hour, a day lasts 24 minutes
    static let maxCatchUpHours = 24.0       // offline progress is capped at one in-game day
    static let homeWage = 8.0              // working from home, available from the start
    static let officeWage = 20.0            // the office job, after graduating
    static let studyHoursNeeded = 24.0
    static let tuitionPerHour = 2.0
    static let shiftHours = 8.0
    static let gasPerHour = 4.0
    static let carPrice = 300.0
    static let mealPrice = 10.0
    static let newSpeciesBonus = 20
    static let walkingEnergyRate = -1.5

    var money = 50.0
    var energy = 70.0
    var happiness = 70.0
    var clock = 5.8                 // in-game hours since day 1, 00:00; starts just before the 6:00 alarm
    var goal = Activity.sleep       // where the character is heading / what they're doing
    var atSpot = true               // arrived at the goal's spot and doing it
    var activityTime = 0.0          // in-game hours spent doing the current goal
    var place = Place.house
    var x = 78.0                    // position inside `place`
    var facing = 1.0                // 1 = right, -1 = left
    var inCar = false
    var hasCar = false
    var studyHours = 0.0
    var fishCaught: [String: Int] = [:]   // fish book: species → how many caught
    var lastUpdate = Date()

    /// Sells a fish from the minigame. The first of each species also earns a bonus.
    /// Returns the bonus paid (0 if the species was already in the fish book).
    mutating func land(_ fish: Fish) -> Int {
        let bonus = fishCaught[fish.rawValue, default: 0] == 0 ? Self.newSpeciesBonus : 0
        fishCaught[fish.rawValue, default: 0] += 1
        money += Double(fish.price + bonus)
        return bonus
    }

    var speciesCaught: Int { Fish.allCases.filter { fishCaught[$0.rawValue, default: 0] > 0 }.count }

    var graduated: Bool { studyHours >= Self.studyHoursNeeded }
    var wage: Double { graduated ? Self.officeWage : Self.homeWage }

    /// Where an activity happens. Work is at home until the character graduates.
    func spot(for activity: Activity) -> (place: Place, x: Double) {
        switch activity {
        case .home: return (.street, World.yard)
        case .work: return graduated ? (.office, 55) : (.house, 94)
        case .study: return (.school, 46)
        case .drive: return (.road, 0)
        case .fish: return (.street, World.fishingSpot)
        case .eat: return (.diner, 54)
        case .sleep: return (.house, 78)
        }
    }

    var day: Int { Int(clock / 24) + 1 }
    var hourOfDay: Double { clock.truncatingRemainder(dividingBy: 24) }

    var clockText: String {
        let minutes = Int(hourOfDay * 60)
        return String(format: "Day %d, %02d:%02d", day, minutes / 60, minutes % 60)
    }

    /// What the character is up to right now, in words.
    var doingText: String {
        if goal == .work && !graduated { return atSpot ? "Working from home" : "Going to the home desk" }
        if atSpot { return goal.title }
        if inCar { return goal == .drive ? "Heading out for a drive" : "Driving home" }
        return goal.headingTitle
    }

    /// Happy people work better: 50%–100% of the wage.
    var moodFactor: Double { 0.5 + happiness / 200 }

    var statusLines: [String] {
        ["\(clockText) · \(doingText)",
         "Money: $\(Int(money))",
         "Energy: \(Int(energy))%  ·  Happiness: \(Int(happiness))%",
         graduated ? "Job: office ($\(Int(Self.officeWage))/h)"
                   : "Job: from home ($\(Int(Self.homeWage))/h) · School: \(Int(studyHours))/\(Int(Self.studyHoursNeeded)) h",
         hasCar ? "Car: owned" : "Car: not yet ($\(Int(Self.carPrice)))",
         "Fish book: \(speciesCaught)/\(Fish.allCases.count) species"]
    }

    /// Runs the simulation up to `now`.
    mutating func catchUp(to now: Date = Date()) -> [LifeEvent] {
        let seconds = max(0, now.timeIntervalSince(lastUpdate))
        lastUpdate = now
        return advance(hours: min(seconds / Self.secondsPerGameHour, Self.maxCatchUpHours))
    }

    mutating func advance(hours: Double) -> [LifeEvent] {
        var events: [LifeEvent] = []
        var left = hours
        while left > 0 {
            let dt = min(left, 0.01)
            left -= dt
            step(dt, &events)
        }
        return events
    }

    private mutating func step(_ dt: Double, _ events: inout [LifeEvent]) {
        clock += dt
        let wasThere = atSpot
        atSpot = travel(dt)
        if atSpot && !wasThere { arrive(&events) }

        energy = min(100, max(0, energy + (atSpot ? goal.energyRate : Self.walkingEnergyRate) * dt))
        happiness = min(100, max(0, happiness + (atSpot ? goal.happinessRate : 0) * dt))

        if atSpot {
            activityTime += dt
            doActivity(dt, &events)
        }
        if energy < 8 && goal != .sleep && goal != .eat {
            setGoal(.sleep)
            events.append(.tooTired)
        }
    }

    private mutating func arrive(_ events: inout [LifeEvent]) {
        activityTime = 0
        guard goal == .eat else { return }
        if money >= Self.mealPrice {
            money -= Self.mealPrice
        } else {
            setGoal(.home)
            events.append(.cantAffordMeal)
        }
    }

    private mutating func doActivity(_ dt: Double, _ events: inout [LifeEvent]) {
        switch goal {
        case .home:
            if hourOfDay >= 23 || hourOfDay < 5 {
                setGoal(.sleep)
                events.append(.bedtime)
            }
        case .work:
            money += wage * moodFactor * dt
            if activityTime >= Self.shiftHours {
                setGoal(.home)
                events.append(.shiftOver)
            }
        case .study:
            money -= Self.tuitionPerHour * dt
            studyHours += dt
            if graduated {
                setGoal(.home)
                events.append(.graduated)
            } else if money <= 0 {
                money = 0
                setGoal(.home)
                events.append(.outOfTuition)
            }
        case .drive:
            money -= Self.gasPerHour * dt
            if money <= 0 {
                money = 0
                setGoal(.home)
                events.append(.outOfGas)
            }
        case .fish:
            break   // catches come from the fishing minigame
        case .eat:
            if activityTime >= 1 {
                setGoal(.home)
                events.append(.mealDone)
            }
        case .sleep:
            // The alarm rings at 6:00; with little energy left, sleep in until rested.
            let daytime = (6..<22).contains(hourOfDay)
            if daytime && (energy >= 100 || (energy >= 50 && hourOfDay < 7)) {
                setGoal(.home)
                events.append(.wokeUp)
            }
        }
    }

    private mutating func setGoal(_ next: Activity) {
        goal = next
        atSpot = false
        activityTime = 0
    }

    // MARK: Getting around

    private enum Crossing {
        case enter(Place, at: Double), getInCar, parkCar
    }

    /// The next stretch to walk (or drive) inside the current place, and what happens at its end.
    /// `nil` means the character is at the goal's spot.
    private func nextLeg() -> (to: Double, then: Crossing?)? {
        let spot = spot(for: goal)
        if inCar {
            if goal == .drive {
                return place == .road ? nil : (World.streetLength, .enter(.road, at: 0))
            }
            if place == .road { return (x, .enter(.street, at: World.streetLength)) }
            return (World.parking, .parkCar)
        }
        if goal == .drive {
            if place == .street { return (World.parking, .getInCar) }
            return (place.doorX, .enter(.street, at: place.streetDoorX))
        }
        if place == spot.place { return x == spot.x ? nil : (spot.x, nil) }
        if place != .street { return (place.doorX, .enter(.street, at: place.streetDoorX)) }
        return (spot.place.streetDoorX, .enter(spot.place, at: spot.place.doorX))
    }

    /// Moves along the route for `dt` hours. Returns true when at the goal's spot.
    private mutating func travel(_ dt: Double) -> Bool {
        if place == .road && goal == .drive {
            x = (x + World.roadSpeed * dt).truncatingRemainder(dividingBy: 100_000)
            return true
        }
        var budget = (inCar ? World.carSpeed : World.walkSpeed) * dt
        while let leg = nextLeg() {
            let distance = leg.to - x
            if distance != 0 { facing = distance > 0 ? 1 : -1 }
            if abs(distance) > budget {
                x += budget * facing
                return false
            }
            budget -= abs(distance)
            x = leg.to
            switch leg.then {
            case let .enter(next, at)?:
                place = next
                x = at
            case .getInCar?:
                inCar = true
            case .parkCar?:
                inCar = false
            case nil:
                break
            }
        }
        return true
    }

    // MARK: Player choices

    /// Whether picking `next` makes sense right now.
    func canStart(_ next: Activity) -> Bool {
        switch next {
        case .home, .sleep: return true
        case .work, .fish: return energy >= 10
        case .study: return energy >= 10 && !graduated && money >= Self.tuitionPerHour
        case .drive: return energy >= 10 && (hasCar ? money >= 1 : money >= Self.carPrice)
        case .eat: return money >= Self.mealPrice
        }
    }

    /// The player picked a destination; picking the current one again heads home.
    /// Returns a message when it can't start or something notable happened.
    mutating func choose(_ next: Activity) -> String? {
        if next == goal {
            setGoal(.home)
            return nil
        }
        guard canStart(next) else {
            switch next {
            case .drive where !hasCar && energy >= 10: return "A car costs $\(Int(Self.carPrice))"
            case .drive where energy >= 10: return "No money for gas"
            case .eat: return "A meal costs $\(Int(Self.mealPrice))"
            case .study where graduated: return "Already graduated"
            case .study where energy >= 10: return "No money for tuition"
            default: return "Too tired. Sleep first."
            }
        }
        var message: String?
        if next == .drive && !hasCar {
            money -= Self.carPrice
            hasCar = true
            message = "New car!"
        }
        setGoal(next)
        return message
    }

    // MARK: Saving

    private static let saveKey = "life.v2"

    static func load() -> Life {
        guard let data = UserDefaults.standard.data(forKey: saveKey),
              let life = try? JSONDecoder().decode(Life.self, from: data) else { return Life() }
        return life
    }

    func save() {
        guard let data = try? JSONEncoder().encode(self) else { return }
        UserDefaults.standard.set(data, forKey: Self.saveKey)
    }
}

extension Life {
    /// Reads a save, keeping defaults for anything missing, so new fields don't wipe progress.
    init(from decoder: Decoder) throws {
        self.init()
        let saved = try decoder.container(keyedBy: CodingKeys.self)
        func load<T: Decodable>(_ key: CodingKeys, into value: inout T) {
            if let decoded = try? saved.decode(T.self, forKey: key) { value = decoded }
        }
        load(.money, into: &money)
        load(.energy, into: &energy)
        load(.happiness, into: &happiness)
        load(.clock, into: &clock)
        load(.goal, into: &goal)
        load(.atSpot, into: &atSpot)
        load(.activityTime, into: &activityTime)
        load(.place, into: &place)
        load(.x, into: &x)
        load(.facing, into: &facing)
        load(.inCar, into: &inCar)
        load(.hasCar, into: &hasCar)
        load(.studyHours, into: &studyHours)
        load(.fishCaught, into: &fishCaught)
        load(.lastUpdate, into: &lastUpdate)
    }
}

// MARK: - Fishing

/// Everything that lives in the lake. Rarer fish are faster and leave a smaller catch zone.
enum Fish: String, CaseIterable {
    case minnow, perch, carp, bass, catfish, koi

    var name: String {
        switch self {
        case .minnow: return "Minnow"
        case .perch: return "Perch"
        case .carp: return "Carp"
        case .bass: return "Bass"
        case .catfish: return "Catfish"
        case .koi: return "Golden Koi"
        }
    }

    var price: Int {
        switch self {
        case .minnow: return 4
        case .perch: return 8
        case .carp: return 12
        case .bass: return 14
        case .catfish: return 20
        case .koi: return 60
        }
    }

    /// How often it bites, relative to the others.
    var weight: Double {
        switch self {
        case .minnow: return 35
        case .perch: return 28
        case .carp: return 15
        case .bass: return 15
        case .catfish: return 12
        case .koi: return 3
        }
    }

    var nightOnly: Bool { self == .catfish }

    /// Swimming speed in the reel bar (bar widths per second) and how often it changes direction (per second).
    var speed: Double {
        switch self {
        case .minnow: return 0.25
        case .perch: return 0.3
        case .carp: return 0.3
        case .bass: return 0.4
        case .catfish: return 0.45
        case .koi: return 0.55
        }
    }

    var restlessness: Double {
        switch self {
        case .minnow: return 0.5
        case .perch: return 0.7
        case .carp: return 0.5
        case .bass: return 0.9
        case .catfish: return 1
        case .koi: return 1.3
        }
    }

    /// Half the width of the catch zone (in bar widths).
    var zoneHalfWidth: Double {
        switch self {
        case .minnow: return 0.16
        case .perch: return 0.15
        case .carp: return 0.14
        case .bass: return 0.13
        case .catfish: return 0.12
        case .koi: return 0.11
        }
    }

    static func random(hour: Double) -> Fish {
        let night = hour >= 20 || hour < 5
        let pool = allCases.filter { night || !$0.nightOnly }
        var roll = Double.random(in: 0..<pool.reduce(0) { $0 + $1.weight })
        for fish in pool {
            roll -= fish.weight
            if roll < 0 { return fish }
        }
        return .minnow
    }
}

/// The fishing minigame, in real seconds:
/// 1. wait for a bite (clicking now is too early),
/// 2. the bobber dips: click within a second to hook the fish,
/// 3. reel: hold to push the catch zone right, release to let it drift left.
///    The catch meter fills while the fish is inside it (5 seconds to land it) and drains while it's
///    outside, when the escape meter fills instead.
struct FishingGame {
    enum Phase: Equatable { case waiting, bite, hooked, reeling, resting }
    enum Outcome { case tooEarly, hooked, missedBite, escaped, caught(Fish) }

    static let biteWindow = 1.0
    static let holdToCatch = 5.0
    static let holdDrainRate = 1.0    // catch-meter seconds lost per second the fish is outside the zone

    private(set) var phase = Phase.waiting
    private(set) var timer = Double.random(in: 3...10)   // seconds left in the current phase
    private(set) var fish = Fish.minnow
    private(set) var zone = 0.5                          // catch zone center, 0…1 across the bar
    private(set) var fishX = 0.5
    private(set) var hold = 0.0                          // catch meter, in seconds (landed at `holdToCatch`)
    private(set) var escape = 0.0                        // 0…1, the fish is gone at 1
    private(set) var zoneSpeed = 0.0
    private var fishTarget = 0.5

    var fishInZone: Bool { abs(fishX - zone) <= fish.zoneHalfWidth }

    /// A click on the water.
    mutating func press() -> Outcome? {
        switch phase {
        case .waiting:
            wait()
            return .tooEarly
        case .bite:
            phase = .hooked
            timer = 0.5
            return .hooked
        case .hooked, .reeling, .resting:
            return nil
        }
    }

    mutating func update(_ dt: Double, holding: Bool, hour: Double) -> Outcome? {
        timer -= dt
        switch phase {
        case .waiting:
            if timer <= 0 {
                fish = .random(hour: hour)
                phase = .bite
                timer = Self.biteWindow
            }
        case .bite:
            if timer <= 0 {
                rest()
                return .missedBite
            }
        case .hooked:
            if timer <= 0 { startReeling() }
        case .reeling:
            return reel(dt, holding: holding)
        case .resting:
            if timer <= 0 { wait() }
        }
        return nil
    }

    private mutating func wait() {
        phase = .waiting
        timer = .random(in: 3...10)
    }

    private mutating func rest() {
        phase = .resting
        timer = 1.5
    }

    private mutating func startReeling() {
        phase = .reeling
        zone = 0.5
        zoneSpeed = 0
        fishX = .random(in: 0.2...0.8)
        fishTarget = fishX
        hold = 0
        escape = 0
    }

    private mutating func reel(_ dt: Double, holding: Bool) -> Outcome? {
        // The zone accelerates right while holding and drifts back left when released.
        zoneSpeed = min(1, max(-1, zoneSpeed + (holding ? 3.5 : -3.5) * dt))
        zone += zoneSpeed * dt
        let half = fish.zoneHalfWidth
        if zone < half { zone = half; zoneSpeed = max(0, zoneSpeed) }
        if zone > 1 - half { zone = 1 - half; zoneSpeed = min(0, zoneSpeed) }

        // The fish darts toward a target and picks a new one now and then.
        let distance = fishTarget - fishX
        fishX += (distance < 0 ? -1 : 1) * min(abs(distance), fish.speed * dt)
        if abs(distance) < 0.01 || Double.random(in: 0..<1) < fish.restlessness * dt {
            fishTarget = .random(in: 0.05...0.95)
        }

        if fishInZone {
            hold += dt
            escape = max(0, escape - dt * 0.1)
        } else {
            hold = max(0, hold - dt * Self.holdDrainRate)
            escape += dt * 0.35
        }
        if hold >= Self.holdToCatch {
            rest()
            return .caught(fish)
        }
        if escape >= 1 {
            rest()
            return .escaped
        }
        return nil
    }
}

// MARK: - Drawing helpers

struct RGB {
    var r, g, b: CGFloat

    init(_ hex: Int) {
        r = CGFloat((hex >> 16) & 0xff) / 255
        g = CGFloat((hex >> 8) & 0xff) / 255
        b = CGFloat(hex & 0xff) / 255
    }

    init(r: CGFloat, g: CGFloat, b: CGFloat) {
        self.r = r
        self.g = g
        self.b = b
    }

    func mix(_ other: RGB, _ t: CGFloat) -> RGB {
        RGB(r: r + (other.r - r) * t, g: g + (other.g - g) * t, b: b + (other.b - b) * t)
    }

    func cg(_ alpha: CGFloat = 1) -> CGColor { CGColor(srgbRed: r, green: g, blue: b, alpha: alpha) }
}

/// Cozy flat palette.
private enum C {
    static let day = RGB(0x9fd3f2), night = RGB(0x1b1f45), sunset = RGB(0xf4a06b), nightTint = RGB(0x0b0e2a)
    static let sun = RGB(0xffd65a), moon = RGB(0xf2efd8), star = RGB(0xffffff), cloud = RGB(0xffffff)
    static let skin = RGB(0xf1c08f), hair = RGB(0x4a3326), eye = RGB(0x2b2b2b)
    static let shirt = RGB(0x5b8def), shirtDark = RGB(0x4672c9), pants = RGB(0x34405e)
    static let grass = RGB(0x7cbf6a), sidewalk = RGB(0xd9cdb6), hill = RGB(0xa6d58e), leaf = RGB(0x4f9a5a)
    static let trunk = RGB(0x8a5a3b)
    static let houseWall = RGB(0xf3e3c3), roof = RGB(0xd0674f), door = RGB(0x8a5a3b), glass = RGB(0xbfe4f7)
    static let lamp = RGB(0xffd982), car = RGB(0xe2574c), tire = RGB(0x2e2e33), hub = RGB(0xb9bcc4)
    static let asphalt = RGB(0x55565e), dash = RGB(0xf1f1e6), hillFar = RGB(0x8fbf9a), building = RGB(0xa9b3c7)
    static let pole = RGB(0x6c6f78)
    static let officeWall = RGB(0xe7e1d6), officeFloor = RGB(0xa98b6d), desk = RGB(0x9c6b45), monitor = RGB(0x3a4150)
    static let screen = RGB(0x24324a), code = RGB(0x7fe0a8), chair = RGB(0x4a4f5c), pot = RGB(0xc9714f)
    static let city = RGB(0x8d97ab), windowFrame = RGB(0x8a7a66), officeTower = RGB(0x8e9ab3)
    static let dinerWall = RGB(0xf2c88f), awning = RGB(0xd9534f)
    static let water = RGB(0x4f93c9), wave = RGB(0x8cc3ea), shore = RGB(0x6aa36b), forest = RGB(0x3f7d52)
    static let wood = RGB(0xa8754a), rod = RGB(0x5a4030), line = RGB(0xffffff), bobber = RGB(0xe5484d)
    static let fish = RGB(0xf2994a)
    static let kitchenWall = RGB(0xf6dcb2), tileA = RGB(0xe9e2d4), tileB = RGB(0xcfc4b0)
    static let bun = RGB(0xe0a458), patty = RGB(0x6b3e26), lettuce = RGB(0x7cc46a), plate = RGB(0xffffff)
    static let mug = RGB(0x6aa5d8)
    static let bedroomWall = RGB(0x515a8c), bedFrame = RGB(0x7d5236), sheet = RGB(0xf4f1ea), blanket = RGB(0xf0a35e)
    static let pillow = RGB(0xffffff)
    static let briefcase = RGB(0x9a6a3a), gold = RGB(0xe8c15a), fishIcon = RGB(0x4aa3c9), moonIcon = RGB(0xf2c94c)
    static let cap = RGB(0x4a5a8c), brick = RGB(0xc98a6b), schoolWall = RGB(0xf4ecd2), board = RGB(0x2f5a46)
    static let chalk = RGB(0xf2f2e6), laptop = RGB(0xb9bcc4)
}

private func pt(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: x, y: y) }

private extension CGContext {
    func fill(_ rect: CGRect, _ color: CGColor) {
        setFillColor(color)
        fill(rect)
    }

    func fillRound(_ rect: CGRect, _ radius: CGFloat, _ color: CGColor) {
        let r = min(radius, rect.width / 2, rect.height / 2)
        setFillColor(color)
        addPath(CGPath(roundedRect: rect, cornerWidth: r, cornerHeight: r, transform: nil))
        fillPath()
    }

    func fillCircle(_ center: CGPoint, _ radius: CGFloat, _ color: CGColor) {
        setFillColor(color)
        fillEllipse(in: CGRect(x: center.x - radius, y: center.y - radius, width: radius * 2, height: radius * 2))
    }

    func fillPolygon(_ points: [CGPoint], _ color: CGColor) {
        setFillColor(color)
        addLines(between: points)
        closePath()
        fillPath()
    }

    /// A crescent moon: the disk minus an offset disk.
    func fillCrescent(_ center: CGPoint, _ radius: CGFloat, _ color: CGColor) {
        saveGState()
        addRect(CGRect(x: center.x - radius * 3, y: center.y - radius * 3, width: radius * 6, height: radius * 6))
        addEllipse(in: CGRect(x: center.x - radius * 0.4, y: center.y - radius * 0.45, width: radius * 1.75, height: radius * 1.75))
        clip(using: .evenOdd)
        fillCircle(center, radius, color)
        restoreGState()
    }

    func stroke(_ points: [CGPoint], _ width: CGFloat, _ color: CGColor) {
        setStrokeColor(color)
        setLineWidth(width)
        setLineCap(.round)
        setLineJoin(.round)
        addLines(between: points)
        strokePath()
    }

    /// Runs `draw` mirrored horizontally around `x` when `facing` is negative.
    func mirrored(around x: CGFloat, facing: CGFloat, _ draw: () -> Void) {
        saveGState()
        translateBy(x: x, y: 0)
        scaleBy(x: facing < 0 ? -1 : 1, y: 1)
        translateBy(x: -x, y: 0)
        draw()
        restoreGState()
    }
}

// MARK: - View

/// The whole game, drawn inside the status item: HUD | scene | destination buttons.
final class LifeView: NSView, NSViewToolTipOwner {
    static let hudWidth: CGFloat = 40
    static let sceneWidth: CGFloat = 150
    static let buttonWidth: CGFloat = 16
    static let gap: CGFloat = 3
    static let buttons: [Activity] = [.work, .study, .drive, .fish, .eat, .sleep]
    static let totalWidth = hudWidth + gap + sceneWidth + gap + CGFloat(buttons.count) * buttonWidth

    private let W = LifeView.sceneWidth
    private let gy: CGFloat = 3             // ground line inside a scene

    private(set) var life = Life.load()
    var onMenuRequest: (() -> Void)?

    private var time = 0.0                  // animation clock, seconds
    private var lastFrame: CFTimeInterval = 0
    private var timer: Timer?
    private var screensAsleep = false
    private var doorFadeStart = -10.0       // going through a door fades the new place in
    private var message: String?
    private var messageUntil = 0.0
    private var floaters: [(text: String, x: CGFloat, start: Double)] = []
    private var fishing = FishingGame()
    private var holding = false             // mouse held down on the scene (reels in the catch zone)
    private var wasAtPond = false
    private var catchShown: (fish: Fish, start: Double)?
    private var moneyMark = 0               // shows "+$5" while working each time this goes up
    private var lastHUDState: [Int] = []

    override init(frame: NSRect) {
        super.init(frame: frame)
        let moneyBefore = life.money
        let away = Date().timeIntervalSince(life.lastUpdate)
        _ = life.catchUp()
        if away > 120 {
            let gained = Int(life.money - moneyBefore)
            show(gained >= 0 ? "Welcome back! +$\(gained)" : "Welcome back! −$\(-gained)")
        }
        life.save()
        moneyMark = Int(life.money / 5)

        let workspace = NSWorkspace.shared.notificationCenter
        workspace.addObserver(self, selector: #selector(screensDidSleep),
                              name: NSWorkspace.screensDidSleepNotification, object: nil)
        workspace.addObserver(self, selector: #selector(screensDidWake),
                              name: NSWorkspace.screensDidWakeNotification, object: nil)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    var statusLines: [String] { life.statusLines }

    func save() {
        _ = life.catchUp()
        life.save()
    }

    func startOver() {
        life = Life()
        life.save()
        moneyMark = Int(life.money / 5)
        doorFadeStart = time
        show("A fresh start!")
    }

    // MARK: Layout

    private var hudRect: NSRect { NSRect(x: 0, y: 0, width: Self.hudWidth, height: bounds.height) }

    private var sceneRect: NSRect {
        NSRect(x: Self.hudWidth + Self.gap, y: 1, width: Self.sceneWidth, height: bounds.height - 2)
    }

    private func buttonRect(_ index: Int) -> NSRect {
        NSRect(x: sceneRect.maxX + Self.gap + CGFloat(index) * Self.buttonWidth, y: 0,
               width: Self.buttonWidth, height: bounds.height)
    }

    private func button(at point: NSPoint) -> Activity? {
        Self.buttons.indices.first { buttonRect($0).contains(point) }.map { Self.buttons[$0] }
    }

    override func setFrameSize(_ newSize: NSSize) {
        super.setFrameSize(newSize)
        removeAllToolTips()
        addToolTip(NSRect(x: 0, y: 0, width: sceneRect.maxX, height: bounds.height), owner: self, userData: nil)
        for index in Self.buttons.indices {
            addToolTip(buttonRect(index), owner: self, userData: nil)
        }
    }

    func view(_ view: NSView, stringForToolTip tag: NSView.ToolTipTag, point: NSPoint,
              userData data: UnsafeMutableRawPointer?) -> String {
        guard let activity = button(at: point) else { return life.statusLines.joined(separator: "\n") }
        let hint: String
        switch activity {
        case .work:
            hint = life.graduated
                ? "Go to the office: earn up to $\(Int(Life.officeWage))/h for an \(Int(Life.shiftHours))-hour shift."
                : "Work from home: up to $\(Int(Life.homeWage))/h. Study at school to get the office job ($\(Int(Life.officeWage))/h)."
        case .study:
            hint = life.graduated
                ? "Graduated! The office job is yours."
                : "Go to school: \(Int(life.studyHours))/\(Int(Life.studyHoursNeeded)) h studied, $\(Int(Life.tuitionPerHour))/h tuition."
        case .drive: hint = life.hasCar ? "Go for a drive: lots of fun, $\(Int(Life.gasPerHour))/h for gas."
                                        : "Buy a car for $\(Int(Life.carPrice)), then go for a drive."
        case .fish: hint = "Go fishing at the lake: click when the bobber dips, then hold to reel. "
            + "Fish book: \(life.speciesCaught)/\(Fish.allCases.count) species."
        case .eat: hint = "Eat at the diner: a $\(Int(Life.mealPrice)) meal that restores energy."
        case .sleep: hint = "Go to bed and rest."
        case .home: hint = ""
        }
        return activity == life.goal ? hint + "\nClick again to go home." : hint
    }

    // MARK: Input

    override func mouseDown(with event: NSEvent) {
        if event.modifierFlags.contains(.control) {
            onMenuRequest?()
            return
        }
        guard let activity = button(at: convert(event.locationInWindow, from: nil)) else {
            if atPond {
                holding = true
                switch fishing.press() {
                case .tooEarly?: show("Too early!")
                default: break
                }
                needsDisplay = true
            } else {
                show("\(life.clockText) · \(life.doingText)")
            }
            return
        }
        let previous = life
        let events = life.catchUp()
        if let text = life.choose(activity) { show(text) }
        handle(events, previous: previous)
        needsDisplay = true
    }

    override func mouseUp(with event: NSEvent) {
        holding = false
    }

    override func rightMouseDown(with event: NSEvent) {
        onMenuRequest?()
    }

    // MARK: Loop (low frame rate, paused whenever the menu bar can't be seen)

    /// Smooth while moving; calm scenes animate slowly anyway.
    private var framesPerSecond: Double {
        if atPond { return fishing.phase == .waiting ? 15 : 30 }
        if !life.atSpot || life.place == .road || time - doorFadeStart < 0.4 { return 30 }
        return life.goal == .sleep ? 8 : 12
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        NotificationCenter.default.removeObserver(self, name: NSWindow.didChangeOcclusionStateNotification, object: nil)
        if let window {
            NotificationCenter.default.addObserver(self, selector: #selector(visibilityChanged),
                                                   name: NSWindow.didChangeOcclusionStateNotification, object: window)
        }
        visibilityChanged()
    }

    @objc private func screensDidSleep() {
        screensAsleep = true
        visibilityChanged()
    }

    @objc private func screensDidWake() {
        screensAsleep = false
        visibilityChanged()
    }

    @objc private func visibilityChanged() {
        if window?.occlusionState.contains(.visible) == true && !screensAsleep {
            startTimer()
        } else {
            stopTimer()
            save()   // the simulation catches up from the real clock when we're back
        }
    }

    private func startTimer() {
        guard timer == nil else { return }
        lastFrame = CACurrentMediaTime()
        let interval = 1 / framesPerSecond
        let timer = Timer(timeInterval: interval, repeats: true) { [weak self] _ in self?.tick() }
        timer.tolerance = interval * 0.3
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    private func stopTimer() {
        timer?.invalidate()
        timer = nil
    }

    private func tick() {
        let now = CACurrentMediaTime()
        let dt = min(now - lastFrame, 0.25)
        time += dt
        lastFrame = now

        let previous = life
        handle(life.catchUp(), previous: previous)
        updateFishing(dt)
        floaters.removeAll { time - $0.start > 1.2 }
        if message != nil && time > messageUntil { message = nil }

        // Only the scene animates every frame; the HUD and buttons redraw when what they show changes.
        let hud = hudState
        if hud != lastHUDState {
            lastHUDState = hud
            needsDisplay = true
        } else {
            setNeedsDisplay(sceneRect)
        }

        if let timer, abs(timer.timeInterval - 1 / framesPerSecond) > 0.001 {
            stopTimer()
            startTimer()
        }
    }

    /// At the end of the dock the view switches to a close-up of the pond for the minigame.
    private var atPond: Bool { life.place == .street && life.atSpot && life.goal == .fish }

    private func updateFishing(_ dt: Double) {
        if atPond != wasAtPond {
            wasAtPond = atPond
            doorFadeStart = time
            fishing = FishingGame()
            holding = false
        }
        guard atPond else { return }
        switch fishing.update(dt, holding: holding, hour: life.hourOfDay) {
        case .missedBite?:
            show("It spat out the bait")
        case .escaped?:
            show("It got away…")
        case let .caught(fish)?:
            let bonus = life.land(fish)
            life.save()
            catchShown = (fish, time)
            show(bonus > 0 ? "New: \(fish.name)! +$\(fish.price) +$\(bonus)" : "\(fish.name)! +$\(fish.price)")
        default:
            break
        }
    }

    /// Reacts to simulation changes: messages, door fades, saving.
    private func handle(_ events: [LifeEvent], previous: Life) {
        for event in events { show(event.text) }
        let mark = Int(life.money / 5)
        if life.goal == .work && life.atSpot && mark > moneyMark {
            floaters.append(("+$5", life.graduated ? 75 : 108, time))
        }
        moneyMark = mark

        if life.place != previous.place { doorFadeStart = time }
        if life.place != previous.place || life.goal != previous.goal || Int(life.clock) != Int(previous.clock) {
            life.save()
        }
    }

    private func show(_ text: String) {
        message = text
        messageUntil = time + 2.2
        needsDisplay = true
    }

    // MARK: Time of day

    private var hour: Double { life.hourOfDay }

    /// 0 = full day … 1 = full night.
    private var night: CGFloat {
        let h = hour
        if h < 5 || h >= 20.5 { return 1 }
        if h < 7 { return CGFloat(1 - (h - 5) / 2) }
        if h > 18 { return CGFloat((h - 18) / 2.5) }
        return 0
    }

    /// Sky gradient: blue/navy above, glowing orange near the horizon at dawn and dusk.
    private func fillSky(_ ctx: CGContext, _ rect: CGRect) {
        let dawn: Double = max(0, 1 - abs(hour - 6.3) / 1.3)
        let dusk: Double = max(0, 1 - abs(hour - 19) / 1.3)
        let warm = CGFloat(min(1, dawn + dusk))
        let top = C.day.mix(C.night, night)
        let bottom = top.mix(C.sunset, warm * 0.85)
        guard let gradient = CGGradient(colorsSpace: nil, colors: [bottom.cg(), top.cg()] as CFArray,
                                        locations: [0, 1]) else { return }
        ctx.saveGState()
        ctx.clip(to: rect)
        ctx.drawLinearGradient(gradient, start: pt(0, rect.minY), end: pt(0, rect.maxY), options: [])
        ctx.restoreGState()
    }

    // MARK: Drawing

    /// Everything the HUD and buttons display, to know when they need a redraw.
    private var hudState: [Int] {
        [Int(life.money), Int(life.energy), Int(life.happiness), Activity.allCases.firstIndex(of: life.goal) ?? 0]
            + Self.buttons.map { life.canStart($0) ? 1 : 0 }
    }

    override func draw(_ dirtyRect: NSRect) {
        guard let ctx = NSGraphicsContext.current?.cgContext else { return }
        if dirtyRect.intersects(hudRect) { drawHUD(ctx) }
        if dirtyRect.intersects(sceneRect) { drawScene(ctx) }
        for index in Self.buttons.indices where dirtyRect.intersects(buttonRect(index)) {
            drawButton(ctx, index)
        }
    }

    private func drawHUD(_ ctx: CGContext) {
        let ink = NSColor.labelColor
        let money = life.money < 10_000 ? "$\(Int(life.money))" : String(format: "$%.1fk", life.money / 1000)
        let text = NSAttributedString(string: money, attributes: [
            .font: NSFont.monospacedDigitSystemFont(ofSize: 9.5, weight: .semibold),
            .foregroundColor: ink,
        ])
        text.draw(at: NSPoint(x: 2, y: bounds.height - text.size().height))

        for (row, value, color) in [(1, life.energy, NSColor.systemYellow), (0, life.happiness, NSColor.systemPink)] {
            let y = 1.8 + CGFloat(row) * 4
            let fill = value < 20 ? NSColor.systemRed : color
            // icon: bolt for energy, heart for happiness
            if row == 1 {
                ctx.fillPolygon([pt(4.2, y + 3.2), pt(2, y + 0.9), pt(3.4, y + 0.9), pt(2.6, y - 1),
                                 pt(5, y + 1.4), pt(3.6, y + 1.4)], fill.cgColor)
            } else {
                ctx.fillCircle(pt(2.6, y + 1.5), 0.95, fill.cgColor)
                ctx.fillCircle(pt(4.2, y + 1.5), 0.95, fill.cgColor)
                ctx.fillPolygon([pt(1.7, y + 1.2), pt(5.1, y + 1.2), pt(3.4, y - 0.8)], fill.cgColor)
            }
            let bar = CGRect(x: 7.5, y: y, width: Self.hudWidth - 9, height: 2.2)
            ink.withAlphaComponent(0.2).setFill()
            NSBezierPath(roundedRect: bar, xRadius: 1.1, yRadius: 1.1).fill()
            fill.setFill()
            NSBezierPath(roundedRect: CGRect(x: bar.minX, y: y, width: bar.width * CGFloat(value / 100), height: bar.height),
                         xRadius: 1.1, yRadius: 1.1).fill()
        }
    }

    private func drawScene(_ ctx: CGContext) {
        let rect = sceneRect
        let h = rect.height
        ctx.saveGState()
        ctx.addPath(CGPath(roundedRect: rect, cornerWidth: 4, cornerHeight: 4, transform: nil))
        ctx.clip()
        ctx.translateBy(x: rect.minX, y: rect.minY)
        switch life.place {
        case .street where atPond: drawPond(ctx, h)
        case .street: drawStreet(ctx, h)
        case .house: drawHouse(ctx, h)
        case .office: drawOffice(ctx, h)
        case .school: drawSchool(ctx, h)
        case .diner: drawDiner(ctx, h)
        case .road: drawRoad(ctx, h)
        }
        let fade = 1 - (time - doorFadeStart) / 0.35
        if fade > 0 { ctx.fill(CGRect(x: 0, y: 0, width: W, height: h), C.nightTint.cg(CGFloat(fade) * 0.9)) }
        drawFloaters(ctx, height: h)
        if let message { drawPill(message, at: pt(W / 2, h / 2), color: .labelColor) }
        ctx.restoreGState()
    }

    private func drawFloaters(_ ctx: CGContext, height: CGFloat) {
        for floater in floaters {
            let u = CGFloat((time - floater.start) / 1.2)
            ctx.saveGState()
            ctx.setAlpha(1 - u * u)
            drawPill(floater.text, at: pt(floater.x, height * 0.6 + u * 5), color: .systemGreen, size: 8)
            ctx.restoreGState()
        }
    }

    private func drawPill(_ string: String, at center: CGPoint, color: NSColor, size: CGFloat = 9.5) {
        let text = NSAttributedString(string: string, attributes: [
            .font: NSFont.systemFont(ofSize: size, weight: .semibold),
            .foregroundColor: color,
        ])
        let textSize = text.size()
        let origin = NSPoint(x: min(max(center.x - textSize.width / 2, 4), W - textSize.width - 4),
                             y: center.y - textSize.height / 2)
        NSColor.windowBackgroundColor.withAlphaComponent(0.85).setFill()
        NSBezierPath(roundedRect: NSRect(origin: origin, size: textSize).insetBy(dx: -4, dy: -0.5),
                     xRadius: 4, yRadius: 4).fill()
        text.draw(at: origin)
    }

    // MARK: Buttons

    private func drawButton(_ ctx: CGContext, _ index: Int) {
        let activity = Self.buttons[index]
        let rect = buttonRect(index)
        if activity == life.goal {
            NSColor.labelColor.withAlphaComponent(0.18).setFill()
            NSBezierPath(roundedRect: rect.insetBy(dx: 0.5, dy: 2), xRadius: 4, yRadius: 4).fill()
        }
        ctx.saveGState()
        ctx.setAlpha(activity == life.goal || life.canStart(activity) ? 1 : 0.35)
        ctx.translateBy(x: rect.midX, y: rect.midY)
        switch activity {
        case .work:
            ctx.setStrokeColor(C.briefcase.cg())
            ctx.setLineWidth(0.9)
            ctx.addPath(CGPath(roundedRect: CGRect(x: -1.6, y: 1.5, width: 3.2, height: 2.4),
                               cornerWidth: 0.8, cornerHeight: 0.8, transform: nil))
            ctx.strokePath()
            ctx.fillRound(CGRect(x: -4.5, y: -3.5, width: 9, height: 6), 1.2, C.briefcase.cg())
            ctx.fill(CGRect(x: -0.7, y: -0.3, width: 1.4, height: 1.1), C.gold.cg())
        case .drive:
            ctx.fillPolygon([pt(-2.8, 0.6), pt(-1.4, 3), pt(1.8, 3), pt(3.2, 0.6)], C.car.cg())
            ctx.fillRound(CGRect(x: -5, y: -1.9, width: 10, height: 3), 1.2, C.car.cg())
            ctx.fillCircle(pt(-2.8, -2), 1.3, C.tire.cg())
            ctx.fillCircle(pt(2.8, -2), 1.3, C.tire.cg())
        case .fish:
            ctx.fillPolygon([pt(2.6, 0), pt(5.2, 2.2), pt(5.2, -2.2)], C.fishIcon.cg())
            ctx.fillEllipse(in: CGRect(x: -4.6, y: -2, width: 8, height: 4))
            ctx.fillCircle(pt(-2.6, 0.5), 0.5, C.eye.cg())
        case .eat:
            ctx.fillRound(CGRect(x: -4.2, y: 0.4, width: 8.4, height: 3.2), 1.6, C.bun.cg())
            ctx.fill(CGRect(x: -4.6, y: -0.4, width: 9.2, height: 0.9), C.lettuce.cg())
            ctx.fillRound(CGRect(x: -4.4, y: -1.8, width: 8.8, height: 1.5), 0.7, C.patty.cg())
            ctx.fillRound(CGRect(x: -4.2, y: -3.4, width: 8.4, height: 1.7), 0.8, C.bun.cg())
        case .study:
            ctx.fillRound(CGRect(x: -2.8, y: -3.2, width: 5.6, height: 3), 0.8, C.cap.cg())
            ctx.fillPolygon([pt(-5.2, 0.8), pt(0, 3.4), pt(5.2, 0.8), pt(0, -1.8)], C.cap.mix(C.eye, 0.4).cg())
            ctx.stroke([pt(0, 0.8), pt(3.8, -0.4), pt(3.8, -2.6)], 0.6, C.gold.cg())
        case .sleep:
            ctx.fillCrescent(pt(0, 0), 4, C.moonIcon.cg())
        case .home:
            break
        }
        ctx.restoreGState()
    }

    // MARK: Shared scene pieces

    private func drawSky(_ ctx: CGContext, _ h: CGFloat, parallax: CGFloat = 0) {
        fillSky(ctx, CGRect(x: 0, y: 0, width: W, height: h))
        if night > 0.2 {
            for i in 0..<14 {
                let x = CGFloat((i * 37 + 11) % Int(W))
                let y = min(9 + CGFloat((i * 13) % 11), h - 1.5)
                let twinkle = CGFloat(0.6 + 0.4 * sin(time * 1.7 + Double(i)))
                ctx.fillCircle(pt(x, y), 0.45, C.star.cg(night * twinkle))
            }
        }
        if (6...19.5).contains(hour) {
            let u = CGFloat((hour - 6) / 13.5)
            let lift = sin(u * .pi)
            ctx.fillCircle(pt(8 + u * (W - 16), h * 0.42 + lift * h * 0.36), 2.6, C.sun.mix(C.sunset, 1 - lift).cg())
        } else {
            let u = CGFloat((hour >= 19.5 ? hour - 19.5 : hour + 4.5) / 10.5)
            ctx.fillCrescent(pt(8 + u * (W - 16), h * 0.42 + sin(u * .pi) * h * 0.36), 2.2, C.moon.cg())
        }
        for i in 0..<2 {
            let drift = CGFloat(time * (1.6 - Double(i) * 0.5) + Double(i) * 80) - parallax
            let span = W + 24
            let x = (drift.truncatingRemainder(dividingBy: span) + span).truncatingRemainder(dividingBy: span) - 12
            let y = h - 5 - CGFloat(i) * 3
            let color = C.cloud.mix(C.night, night * 0.6).cg(0.9)
            ctx.fillRound(CGRect(x: x, y: y, width: 10, height: 2.4), 1.2, color)
            ctx.fillCircle(pt(x + 4, y + 2.2), 2, color)
            ctx.fillCircle(pt(x + 6.6, y + 1.8), 1.5, color)
        }
    }

    /// Darkens an outdoor scene at night. Lights are drawn after this so they glow.
    private func drawNightTint(_ ctx: CGContext, _ rect: CGRect, strength: CGFloat = 0.45) {
        ctx.fill(rect, C.nightTint.cg(night * strength))
    }

    /// A window to the outside at the current time of day.
    private func drawWindow(_ ctx: CGContext, _ rect: CGRect, skyline: Bool) {
        ctx.fill(rect.insetBy(dx: -1, dy: -1), C.windowFrame.cg())
        ctx.saveGState()
        ctx.clip(to: rect)
        fillSky(ctx, rect)
        if night > 0.2 {
            for i in 0..<4 {
                let star = pt(rect.minX + 2 + CGFloat((i * 7) % Int(rect.width - 3)), rect.maxY - 1.5 - CGFloat(i % 2) * 2)
                ctx.fillCircle(star, 0.4, C.star.cg(night))
            }
        }
        if skyline {
            let heights: [CGFloat] = [5, 8, 6, 9, 4, 7, 5]
            for (i, height) in heights.enumerated() {
                let building = CGRect(x: rect.minX + CGFloat(i) * 4.6, y: rect.minY, width: 4, height: height)
                ctx.fill(building, C.city.mix(C.night, night * 0.7).cg())
                if night > 0.3 && i % 2 == 0 {
                    ctx.fill(CGRect(x: building.minX + 1.2, y: building.maxY - 2.5, width: 1.2, height: 1.2), C.lamp.cg(night))
                }
            }
        }
        ctx.restoreGState()
        ctx.fill(CGRect(x: rect.midX - 0.3, y: rect.minY, width: 0.6, height: rect.height), C.windowFrame.cg())
        ctx.fill(CGRect(x: rect.minX, y: rect.midY - 0.3, width: rect.width, height: 0.6), C.windowFrame.cg())
    }

    /// An interior door (the way back out to the street).
    private func drawDoor(_ ctx: CGContext, centerX: CGFloat) {
        ctx.fill(CGRect(x: centerX - 4, y: gy, width: 8, height: 12), C.windowFrame.cg())
        ctx.fillRound(CGRect(x: centerX - 3.2, y: gy, width: 6.4, height: 11.2), 0.6, C.door.cg())
        ctx.fillCircle(pt(centerX + 1.8, gy + 5.5), 0.5, C.gold.cg())
    }

    private func drawHead(_ ctx: CGContext, center c: CGPoint, facing: CGFloat) {
        ctx.fillCircle(pt(c.x - 0.4 * facing, c.y + 0.5), 2.1, C.hair.cg())
        ctx.fillCircle(pt(c.x + 0.3 * facing, c.y - 0.2), 1.85, C.skin.cg())
        if time.truncatingRemainder(dividingBy: 4) > 0.15 {   // blink now and then
            ctx.fillCircle(pt(c.x + 1.1 * facing, c.y), 0.32, C.eye.cg())
        }
    }

    private func drawPerson(_ ctx: CGContext, x: CGFloat, ground: CGFloat, walkPhase: Double?, facing: CGFloat) {
        let hip = ground + 3.4
        let swing = walkPhase.map { CGFloat(sin($0)) * 1.3 } ?? 0
        ctx.stroke([pt(x - 0.5, hip), pt(x - 0.5 + swing, ground + 0.5)], 1.3, C.pants.cg())
        ctx.stroke([pt(x + 0.5, hip), pt(x + 0.5 - swing, ground + 0.5)], 1.3, C.pants.cg())
        ctx.fillRound(CGRect(x: x - 1.9, y: hip - 0.4, width: 3.8, height: 4.4), 1.4, C.shirt.cg())
        ctx.stroke([pt(x, hip + 3.2), pt(x - swing * 0.7, hip + 0.8)], 1.1, C.shirtDark.cg())
        drawHead(ctx, center: pt(x, hip + 6.1), facing: facing)
    }

    /// The character walking at their simulated position; legs move with the distance covered.
    private func drawWalker(_ ctx: CGContext, x: CGFloat) {
        let moving = !life.atSpot
        drawPerson(ctx, x: x, ground: gy, walkPhase: moving ? life.x * 0.35 : nil, facing: CGFloat(life.facing))
    }

    /// Sitting on a seat, facing right; `hand` is where the front hand is.
    private func drawSeated(_ ctx: CGContext, x: CGFloat, seat: CGFloat, ground: CGFloat, hand: CGPoint) {
        let hip = seat + 0.8
        ctx.stroke([pt(x, hip), pt(x + 3.2, hip), pt(x + 3.6, ground + 0.5)], 1.4, C.pants.cg())
        ctx.fillRound(CGRect(x: x - 1.9, y: hip - 0.4, width: 3.8, height: 4.4), 1.4, C.shirt.cg())
        ctx.stroke([pt(x + 0.3, hip + 3.2), hand], 1.1, C.shirtDark.cg())
        ctx.fillCircle(hand, 0.55, C.skin.cg())
        drawHead(ctx, center: pt(x, hip + 6.1), facing: 1)
    }

    /// A car whose center is at `x`, pointing in `facing`'s direction.
    private func drawCar(_ ctx: CGContext, x: CGFloat, ground: CGFloat, wheelAngle: Double, driver: Bool, facing: CGFloat = 1) {
        ctx.mirrored(around: x, facing: facing) {
            let left = x - 9.5
            let body = C.car.cg()
            ctx.fillPolygon([pt(left + 4.5, ground + 4.6), pt(left + 7, ground + 7.6),
                             pt(left + 12.5, ground + 7.6), pt(left + 15, ground + 4.6)], body)
            ctx.fillPolygon([pt(left + 5.9, ground + 4.9), pt(left + 7.6, ground + 7), pt(left + 9.4, ground + 7),
                             pt(left + 9.4, ground + 4.9)], C.glass.cg())
            ctx.fillPolygon([pt(left + 10.2, ground + 4.9), pt(left + 10.2, ground + 7), pt(left + 12, ground + 7),
                             pt(left + 13.8, ground + 4.9)], C.glass.cg())
            if driver {
                ctx.fillCircle(pt(left + 11, ground + 6.2), 1.05, C.hair.cg())
                ctx.fillCircle(pt(left + 11.4, ground + 5.9), 0.9, C.skin.cg())
            }
            ctx.fillRound(CGRect(x: left, y: ground + 1.6, width: 19, height: 3.4), 1.5, body)
            ctx.fillRound(CGRect(x: left + 17.6, y: ground + 3.3, width: 1.4, height: 0.9), 0.4, C.lamp.cg())
            ctx.fillRound(CGRect(x: left, y: ground + 3.3, width: 1, height: 0.9), 0.4, C.bobber.cg())
            for wheelX in [left + 4.5, left + 14.5] {
                let center = pt(wheelX, ground + 1.7)
                let spoke = pt(center.x + CGFloat(cos(wheelAngle)) * 0.8, center.y + CGFloat(sin(wheelAngle)) * 0.8)
                ctx.fillCircle(center, 1.8, C.tire.cg())
                ctx.fillCircle(center, 0.8, C.hub.cg())
                ctx.stroke([center, spoke], 0.45, C.tire.cg())
            }
        }
    }

    private func drawHeadlights(_ ctx: CGContext, carX: CGFloat, ground: CGFloat, facing: CGFloat) {
        let front = carX + 9.5 * facing
        ctx.fillPolygon([pt(front, ground + 3.8), pt(front + 26 * facing, ground + 6.7),
                         pt(front + 26 * facing, ground - 0.3)], C.lamp.cg(0.3 * night))
    }

    // MARK: Street (outside)

    /// Left edge of the visible part of the street; the camera follows the character.
    private var streetCamera: CGFloat {
        CGFloat(min(max(life.x - Double(W) / 2, 0), World.streetLength - Double(W)))
    }

    private func drawStreet(_ ctx: CGContext, _ h: CGFloat) {
        let cam = streetCamera
        drawSky(ctx, h, parallax: cam * 0.2)

        // far hills, slower than the street
        ctx.move(to: pt(0, gy))
        for x in stride(from: CGFloat(0), through: W, by: 3) {
            let wx = x + cam * 0.3
            ctx.addLine(to: pt(x, gy + 5 + 2.5 * sin(wx * 0.05) + 1.5 * sin(wx * 0.13)))
        }
        ctx.addLine(to: pt(W, gy))
        ctx.closePath()
        ctx.setFillColor(C.hill.cg())
        ctx.fillPath()

        ctx.saveGState()
        ctx.translateBy(x: -cam, y: 0)
        let lake = CGFloat(World.lakeEdge)
        let end = CGFloat(World.streetLength)

        // lake with the far shore
        ctx.fill(CGRect(x: 0, y: gy + 0.6, width: lake, height: 1.4), C.shore.cg())
        for i in 0..<6 {
            ctx.fillCircle(pt(6 + CGFloat(i) * 15, gy + 2.6), 2.2 + CGFloat(i % 3) * 0.5, C.forest.cg())
        }
        ctx.fill(CGRect(x: 0, y: 0, width: lake, height: gy + 0.8), C.water.cg())
        for i in 0..<6 {
            let x = (CGFloat(i) * 17 + CGFloat(time * 3)).truncatingRemainder(dividingBy: lake - 6)
            ctx.fillRound(CGRect(x: x, y: 0.8 + CGFloat(i % 2) * 1.2, width: 4, height: 0.5), 0.25, C.wave.cg())
        }

        // ground: sidewalk with a strip of grass
        ctx.fill(CGRect(x: lake, y: 0, width: end - lake, height: gy), C.sidewalk.cg())
        ctx.fill(CGRect(x: lake, y: gy - 0.8, width: end - lake, height: 0.8), C.grass.cg())

        // dock reaching into the lake
        let dockStart = CGFloat(World.dockEnd)
        ctx.fill(CGRect(x: dockStart + 3, y: 0, width: 1.2, height: gy), C.wood.mix(C.eye, 0.25).cg())
        ctx.fill(CGRect(x: lake - 8, y: 0, width: 1.2, height: gy), C.wood.mix(C.eye, 0.25).cg())
        ctx.fill(CGRect(x: dockStart, y: gy - 0.4, width: lake - dockStart + 4, height: 1.4), C.wood.cg())

        // tree by the yard
        ctx.fill(CGRect(x: 109.2, y: gy, width: 1.6, height: 5), C.trunk.cg())
        ctx.fillCircle(pt(110, gy + 7.6), 3.6, C.leaf.cg())
        ctx.fillCircle(pt(107.7, gy + 6), 2.4, C.leaf.cg())
        ctx.fillCircle(pt(112.3, gy + 6.2), 2.4, C.leaf.cg())

        // home
        let hx = CGFloat(World.homeDoor) - 5.5
        ctx.fill(CGRect(x: hx + 18, y: gy + 10, width: 2.2, height: 4), C.roof.cg())
        ctx.fill(CGRect(x: hx, y: gy, width: 24, height: 8.5), C.houseWall.cg())
        ctx.fillPolygon([pt(hx - 2, gy + 8.5), pt(hx + 12, gy + 14.5), pt(hx + 26, gy + 8.5)], C.roof.cg())
        ctx.fillRound(CGRect(x: hx + 3.5, y: gy, width: 4, height: 6), 1, C.door.cg())
        let homeWindow = CGRect(x: hx + 13, y: gy + 3, width: 7, height: 3.5)
        ctx.fill(homeWindow, C.glass.cg())

        // diner with a striped awning
        let dx = CGFloat(World.dinerDoor) - 8
        ctx.fill(CGRect(x: dx, y: gy, width: 34, height: 10), C.dinerWall.cg())
        ctx.fillRound(CGRect(x: dx + 5.5, y: gy, width: 5, height: 6.5), 0.8, C.door.cg())
        let dinerWindow = CGRect(x: dx + 14, y: gy + 2.5, width: 16, height: 4.5)
        ctx.fill(dinerWindow, C.glass.cg())
        for i in 0..<9 {
            ctx.fill(CGRect(x: dx - 1 + CGFloat(i) * 4, y: gy + 8, width: 4, height: 2),
                     (i % 2 == 0 ? C.awning : C.plate).cg())
        }
        let sign = NSAttributedString(string: "DINER", attributes: [
            .font: NSFont.systemFont(ofSize: 4, weight: .heavy),
            .foregroundColor: NSColor(cgColor: C.awning.cg()) ?? .systemRed,
        ])
        sign.draw(at: NSPoint(x: dx + 17 - sign.size().width / 2, y: gy + 10))

        // school with a pediment and a flag
        let sx = CGFloat(World.schoolDoor) - 15
        ctx.fill(CGRect(x: sx, y: gy, width: 30, height: 10), C.brick.cg())
        ctx.fillPolygon([pt(sx - 1.5, gy + 10), pt(sx + 15, gy + 14), pt(sx + 31.5, gy + 10)], C.schoolWall.cg())
        ctx.fillRound(CGRect(x: sx + 12.5, y: gy, width: 5, height: 6.5), 0.8, C.door.cg())
        var schoolWindows: [CGRect] = []
        for col in [CGFloat(2.5), 7.5, 20.5, 25.5] {
            schoolWindows.append(CGRect(x: sx + col, y: gy + 4, width: 3, height: 3.5))
        }
        for window in schoolWindows { ctx.fill(window, C.glass.cg()) }
        ctx.fill(CGRect(x: sx + 34, y: gy, width: 0.6, height: 14), C.pole.cg())
        let wave = CGFloat(sin(time * 3)) * 0.4
        ctx.fillPolygon([pt(sx + 34.6, gy + 14), pt(sx + 39, gy + 13 + wave), pt(sx + 34.6, gy + 11.6)], C.awning.cg())
        let schoolSign = NSAttributedString(string: "SCHOOL", attributes: [
            .font: NSFont.systemFont(ofSize: 3.2, weight: .heavy),
            .foregroundColor: NSColor(cgColor: C.cap.cg()) ?? .systemBlue,
        ])
        schoolSign.draw(at: NSPoint(x: sx + 15 - schoolSign.size().width / 2, y: gy + 9.6))

        // office tower
        let ox = CGFloat(World.officeDoor) - 12
        ctx.fill(CGRect(x: ox, y: gy, width: 28, height: 15), C.officeTower.cg())
        ctx.fillRound(CGRect(x: ox + 9.5, y: gy, width: 5, height: 5.5), 0.6, C.monitor.cg())
        var officeWindows: [CGRect] = []
        for row in 0..<3 {
            for col in 0..<5 where !(row == 0 && (col == 2 || col == 1)) {
                officeWindows.append(CGRect(x: ox + 2 + CGFloat(col) * 5, y: gy + 2 + CGFloat(row) * 4, width: 3, height: 2.4))
            }
        }
        for window in officeWindows { ctx.fill(window, C.glass.mix(C.city, 0.3).cg()) }

        // lamp posts and the road sign at the end of town
        let lamps: [CGFloat] = [216, 335, 440, 540, 610]
        for x in lamps {
            ctx.fill(CGRect(x: x, y: gy, width: 0.8, height: 11), C.pole.cg())
            ctx.fill(CGRect(x: x - 1.6, y: gy + 10.6, width: 4, height: 0.8), C.pole.cg())
        }
        ctx.fill(CGRect(x: end - 12, y: gy, width: 0.8, height: 7), C.pole.cg())
        ctx.fillPolygon([pt(end - 16, gy + 5), pt(end - 7, gy + 5), pt(end - 5, gy + 6.5),
                         pt(end - 7, gy + 8), pt(end - 16, gy + 8)], C.lettuce.mix(C.forest, 0.5).cg())

        // car and character
        let x = CGFloat(life.x)
        if life.hasCar && !life.inCar {
            drawCar(ctx, x: CGFloat(World.parking), ground: gy - 1.2, wheelAngle: 0, driver: false)
        }
        if life.inCar {
            drawCar(ctx, x: x, ground: gy - 1.2, wheelAngle: -life.x * 0.6, driver: true, facing: CGFloat(life.facing))
        } else if life.atSpot && life.goal == .home {
            // strolls around the yard
            let phase = time * 0.45
            let moving = abs(cos(phase)) > 0.2
            drawPerson(ctx, x: x + 9 * CGFloat(sin(phase)), ground: gy,
                       walkPhase: moving ? time * 7 : nil, facing: cos(phase) >= 0 ? 1 : -1)
        } else {
            drawWalker(ctx, x: x)
        }

        drawNightTint(ctx, CGRect(x: cam, y: 0, width: W, height: h))
        if night > 0.35 {
            ctx.fill(homeWindow, C.lamp.cg(night))
            ctx.fill(dinerWindow, C.lamp.cg(night))
            for window in schoolWindows.prefix(2) { ctx.fill(window, C.lamp.cg(night * 0.8)) }
            for (i, window) in officeWindows.enumerated() where i % 3 != 1 { ctx.fill(window, C.lamp.cg(night * 0.9)) }
            for x in lamps {
                ctx.fillCircle(pt(x + 0.4, gy + 10), 3, C.lamp.cg(0.22 * night))
                ctx.fill(CGRect(x: x - 1.2, y: gy + 10.2, width: 3.2, height: 0.6), C.lamp.cg(night))
            }
            if life.inCar { drawHeadlights(ctx, carX: x, ground: gy - 1.2, facing: CGFloat(life.facing)) }
        }
        ctx.restoreGState()
    }

    // MARK: Fishing minigame

    private func fishColor(_ fish: Fish) -> RGB {
        switch fish {
        case .minnow: return RGB(0xc3ced8)
        case .perch: return RGB(0xd9b84a)
        case .carp: return RGB(0xc98a4b)
        case .bass: return RGB(0x5f8f4e)
        case .catfish: return RGB(0x7a6a5c)
        case .koi: return RGB(0xf29b30)
        }
    }

    /// A fish seen from the side, centered at `c`, pointing in `facing`'s direction.
    private func drawFish(_ ctx: CGContext, _ fish: Fish, at c: CGPoint, length: CGFloat, facing: CGFloat = 1) {
        let color = fishColor(fish).cg()
        ctx.mirrored(around: c.x, facing: facing) {
            let body = CGRect(x: c.x - length * 0.4, y: c.y - length * 0.2, width: length * 0.8, height: length * 0.4)
            ctx.setFillColor(color)
            ctx.fillEllipse(in: body)
            ctx.fillPolygon([pt(body.minX + length * 0.08, c.y), pt(c.x - length * 0.5, c.y + length * 0.2),
                             pt(c.x - length * 0.5, c.y - length * 0.2)], color)
            ctx.fillCircle(pt(body.maxX - length * 0.14, c.y + length * 0.05), max(0.3, length * 0.05), C.eye.cg())
        }
    }

    /// Close-up of the pond: the bobber in the middle, and the reel bar while a fish is hooked.
    private func drawPond(_ ctx: CGContext, _ h: CGFloat) {
        let surfaceTop = h - 4
        fillSky(ctx, CGRect(x: 0, y: surfaceTop, width: W, height: h - surfaceTop))
        ctx.fill(CGRect(x: 0, y: surfaceTop - 0.5, width: W, height: 2.2), C.forest.mix(C.night, night * 0.5).cg())
        ctx.fill(CGRect(x: 0, y: 0, width: W, height: surfaceTop - 0.5), C.water.mix(C.night, night * 0.6).cg())

        // lily pads and reeds on the sides
        for (x, y) in [(CGFloat(14), CGFloat(4)), (26, 9), (128, 5), (140, 10)] {
            ctx.setFillColor(C.leaf.mix(C.night, night * 0.5).cg())
            ctx.fillEllipse(in: CGRect(x: x - 3.5, y: y - 1, width: 7, height: 2))
        }
        for i in 0..<5 {
            let x = CGFloat(2 + i * 2), sway = CGFloat(sin(time * 1.3 + Double(i))) * 0.6
            ctx.stroke([pt(x, 0), pt(x + sway, surfaceTop - 2 - CGFloat(i % 2) * 2)], 0.7, C.forest.cg())
            ctx.stroke([pt(W - x, 0), pt(W - x - sway, surfaceTop - 3 - CGFloat(i % 3))], 0.7, C.forest.cg())
        }

        // the bobber and its ripples
        let bobber = pt(W / 2, h * 0.42)
        let biting = fishing.phase == .bite
        var dip = CGFloat(sin(time * 2)) * 0.3
        if biting { dip = -1.8 + CGFloat(sin(time * 40)) * 0.5 }   // pulled under, shaking
        let rippleCount = biting ? 3 : 2
        for i in 0..<rippleCount {
            let u = CGFloat((time * (biting ? 1.6 : 0.5) + Double(i) / Double(rippleCount)).truncatingRemainder(dividingBy: 1))
            let rx = 2 + u * (biting ? 14 : 10)
            ctx.setStrokeColor(C.wave.cg((1 - u) * 0.8))
            ctx.setLineWidth(0.5)
            ctx.strokeEllipse(in: CGRect(x: bobber.x - rx, y: bobber.y - 0.5 - rx * 0.3, width: rx * 2, height: rx * 0.6))
        }
        ctx.stroke([pt(0, h), pt(bobber.x * 0.5, h - 2), pt(bobber.x, bobber.y + 2 + dip)], 0.3, C.line.cg(0.6))
        ctx.fillCircle(pt(bobber.x, bobber.y + dip), 1.6, C.plate.cg())
        ctx.saveGState()
        ctx.clip(to: CGRect(x: bobber.x - 2, y: bobber.y + dip, width: 4, height: 3))
        ctx.fillCircle(pt(bobber.x, bobber.y + dip), 1.6, C.bobber.cg())
        ctx.restoreGState()
        ctx.fill(CGRect(x: bobber.x - 0.25, y: bobber.y + dip + 1.4, width: 0.5, height: 1.4), C.eye.cg())
        if biting {
            for i in 0..<5 {
                let u = CGFloat((time * 3 + Double(i) / 5).truncatingRemainder(dividingBy: 1))
                let side = CGFloat(i % 2 == 0 ? 1 : -1) * (1.5 + CGFloat(i) * 0.6)
                ctx.fillCircle(pt(bobber.x + side * (1 + u * 2), bobber.y + sin(u * .pi) * 3), 0.45, C.plate.cg(1 - u))
            }
        }

        drawNightTint(ctx, CGRect(x: 0, y: 0, width: W, height: h), strength: 0.25)

        if fishing.phase == .hooked {
            let mark = NSAttributedString(string: "!", attributes: [
                .font: NSFont.systemFont(ofSize: 12, weight: .black),
                .foregroundColor: NSColor.systemYellow,
            ])
            mark.draw(at: NSPoint(x: bobber.x + 3, y: bobber.y - 2))
        }
        if fishing.phase == .reeling { drawReelBar(ctx, h) }
        if let shown = catchShown, time - shown.start < 1.6 {
            let u = CGFloat((time - shown.start) / 1.6)
            drawFish(ctx, shown.fish, at: pt(13, h * 0.3 + sin(u * .pi) * 6), length: 9, facing: -1)   // jumps left of the message
        }
    }

    /// The reel bar: fish, catch zone, hold progress (green) and escape meter (red).
    private func drawReelBar(_ ctx: CGContext, _ h: CGFloat) {
        let bar = CGRect(x: 18, y: h * 0.5 - 3.5, width: W - 36, height: 7)
        ctx.fillRound(bar.insetBy(dx: -1, dy: -1), 3, C.nightTint.cg(0.55))
        let half = CGFloat(fishing.fish.zoneHalfWidth) * bar.width
        let zoneX = bar.minX + CGFloat(fishing.zone) * bar.width
        ctx.fillRound(CGRect(x: zoneX - half, y: bar.minY, width: half * 2, height: bar.height), 2.5,
                      C.code.cg(fishing.fishInZone ? 0.75 : 0.4))
        let wiggle = CGFloat(sin(time * 12)) * 0.4
        drawFish(ctx, fishing.fish, at: pt(bar.minX + CGFloat(fishing.fishX) * bar.width, bar.midY + wiggle), length: 6,
                 facing: sin(time * 3) > 0 ? 1 : -1)

        let progress = CGFloat(fishing.hold / FishingGame.holdToCatch)
        ctx.fillRound(CGRect(x: bar.minX, y: bar.maxY + 1.2, width: bar.width, height: 1.3), 0.6, C.plate.cg(0.3))
        ctx.fillRound(CGRect(x: bar.minX, y: bar.maxY + 1.2, width: bar.width * progress, height: 1.3), 0.6, C.code.cg())
        ctx.fillRound(CGRect(x: bar.minX, y: bar.minY - 2.5, width: bar.width, height: 1.3), 0.6, C.plate.cg(0.3))
        ctx.fillRound(CGRect(x: bar.minX, y: bar.minY - 2.5, width: bar.width * CGFloat(min(1, fishing.escape)), height: 1.3),
                      0.6, C.bobber.cg())

        let hint = NSAttributedString(string: holding ? "▶" : "hold", attributes: [
            .font: NSFont.systemFont(ofSize: 5, weight: .bold),
            .foregroundColor: NSColor.white.withAlphaComponent(0.8),
        ])
        hint.draw(at: NSPoint(x: bar.maxX + 2.5, y: bar.midY - hint.size().height / 2))
    }

    // MARK: Inside

    private func drawOffice(_ ctx: CGContext, _ h: CGFloat) {
        ctx.fill(CGRect(x: 0, y: 0, width: W, height: h), C.officeWall.cg())
        drawWindow(ctx, CGRect(x: 22, y: gy + 5, width: 28, height: h - gy - 8), skyline: true)
        ctx.fill(CGRect(x: 0, y: 0, width: W, height: gy), C.officeFloor.cg())
        drawDoor(ctx, centerX: CGFloat(Place.office.doorX))

        // wall clock shows the in-game time
        let clock = pt(124, h - 6.5)
        ctx.fillCircle(clock, 3.2, C.windowFrame.cg())
        ctx.fillCircle(clock, 2.7, C.plate.cg())
        let hourAngle = CGFloat.pi / 2 - CGFloat(hour.truncatingRemainder(dividingBy: 12) / 12) * 2 * .pi
        let minuteAngle = CGFloat.pi / 2 - CGFloat(hour.truncatingRemainder(dividingBy: 1)) * 2 * .pi
        ctx.stroke([clock, pt(clock.x + cos(hourAngle) * 1.4, clock.y + sin(hourAngle) * 1.4)], 0.6, C.eye.cg())
        ctx.stroke([clock, pt(clock.x + cos(minuteAngle) * 2.1, clock.y + sin(minuteAngle) * 2.1)], 0.4, C.eye.cg())

        // plant
        ctx.fillCircle(pt(106, gy + 5), 2.2, C.leaf.cg())
        ctx.fillCircle(pt(104.4, gy + 6.6), 1.5, C.leaf.cg())
        ctx.fillCircle(pt(107.8, gy + 6.8), 1.4, C.leaf.cg())
        ctx.fillRound(CGRect(x: 104, y: gy, width: 4, height: 3.6), 0.8, C.pot.cg())

        // desk + computer (code scrolls only while someone works)
        let working = life.atSpot && life.goal == .work
        let dx: CGFloat = 60
        ctx.fill(CGRect(x: dx + 2, y: gy, width: 1.2, height: 5), C.desk.mix(C.eye, 0.2).cg())
        ctx.fill(CGRect(x: dx + 22.8, y: gy, width: 1.2, height: 5), C.desk.mix(C.eye, 0.2).cg())
        ctx.fill(CGRect(x: dx, y: gy + 5, width: 26, height: 1.2), C.desk.cg())
        ctx.fill(CGRect(x: dx + 14, y: gy + 6.2, width: 1.2, height: 1.4), C.monitor.cg())
        ctx.fillRound(CGRect(x: dx + 9, y: gy + 7.5, width: 11, height: 7), 0.8, C.monitor.cg())
        ctx.fill(CGRect(x: dx + 10, y: gy + 8.5, width: 9, height: 5), C.screen.cg())
        if working {
            for row in 0..<3 {
                let seed = Int(time * 3) + row * 5
                let width = 2 + CGFloat((seed * 7) % 6)
                ctx.fill(CGRect(x: dx + 10.8, y: gy + 9.3 + CGFloat(row) * 1.5, width: width, height: 0.7), C.code.cg())
            }
        }

        // chair, then the character typing or walking
        let px: CGFloat = 55
        ctx.fill(CGRect(x: px - 3.3, y: gy + 3.2, width: 1, height: 6), C.chair.cg())
        ctx.fill(CGRect(x: px - 2.5, y: gy + 3.2, width: 5.5, height: 1), C.chair.cg())
        ctx.fill(CGRect(x: px - 0.2, y: gy, width: 1, height: 3.2), C.chair.cg())
        if working {
            let tap = Int(time * 8) % 2 == 0
            drawSeated(ctx, x: px, seat: gy + 4.2, ground: gy,
                       hand: pt(dx + 4 + (tap ? 0 : 1.2), gy + 6.7 + (tap ? 0 : 0.4)))
        } else {
            drawWalker(ctx, x: CGFloat(life.x))
        }
    }

    private func drawDiner(_ ctx: CGContext, _ h: CGFloat) {
        ctx.fill(CGRect(x: 0, y: 0, width: W, height: h), C.kitchenWall.cg())
        drawWindow(ctx, CGRect(x: 98, y: gy + 6, width: 18, height: h - gy - 9), skyline: false)
        for i in 0...Int(W / 4) {
            ctx.fill(CGRect(x: CGFloat(i) * 4, y: 0, width: 4, height: gy), (i % 2 == 0 ? C.tileA : C.tileB).cg())
        }
        drawDoor(ctx, centerX: CGFloat(Place.diner.doorX))

        // shelf with jars
        ctx.fill(CGRect(x: 124, y: gy + 9, width: 18, height: 0.8), C.wood.cg())
        for (i, color) in [C.fish, C.lettuce, C.mug].enumerated() {
            ctx.fillRound(CGRect(x: 126 + CGFloat(i) * 5, y: gy + 9.8, width: 2.6, height: 3.2), 0.6, color.cg())
        }

        // table, stool, plate and mug
        let tx: CGFloat = 60
        ctx.fill(CGRect(x: tx + 11, y: gy, width: 1.6, height: 5), C.wood.mix(C.eye, 0.25).cg())
        ctx.fill(CGRect(x: tx, y: gy + 5, width: 24, height: 1.2), C.wood.cg())
        let px: CGFloat = 54
        ctx.fill(CGRect(x: px - 0.3, y: gy, width: 0.9, height: 3.6), C.chair.cg())
        ctx.fill(CGRect(x: px - 2.2, y: gy + 3.6, width: 5, height: 0.9), C.chair.cg())
        ctx.fillRound(CGRect(x: tx + 2.5, y: gy + 6.2, width: 7, height: 0.7), 0.35, C.plate.cg())
        ctx.fillRound(CGRect(x: tx + 15, y: gy + 6.2, width: 2.4, height: 2.8), 0.5, C.mug.cg())

        guard life.atSpot && life.goal == .eat else {
            drawWalker(ctx, x: CGFloat(life.x))
            return
        }
        let k = CGFloat((1 - cos(time * 2.6)) / 2)   // 0 = at the plate, 1 = at the mouth
        drawSeated(ctx, x: px, seat: gy + 3.8, ground: gy, hand: pt(tx + 4 - k * 6, gy + 7 + k * 3))

        // a burger that gets smaller bite by bite, and a steaming mug
        let left = CGFloat(max(0.15, 1 - life.activityTime))
        let bw = 4.6 * left
        let bx = tx + 6 - bw / 2
        ctx.fillRound(CGRect(x: bx, y: gy + 6.9, width: bw, height: 0.9), 0.4, C.bun.cg())
        ctx.fill(CGRect(x: bx - 0.2, y: gy + 7.8, width: bw + 0.4, height: 0.8), C.patty.cg())
        ctx.fill(CGRect(x: bx - 0.3, y: gy + 8.6, width: bw + 0.6, height: 0.4), C.lettuce.cg())
        ctx.fillRound(CGRect(x: bx, y: gy + 9, width: bw, height: 1.6), 0.8, C.bun.cg())
        for i in 0..<2 {
            let u = (time * 0.6 + Double(i) * 0.5).truncatingRemainder(dividingBy: 1)
            ctx.fillCircle(pt(tx + 16.2 + CGFloat(sin(u * 6)) * 0.6, gy + 9.5 + CGFloat(u) * 5), 0.5,
                           C.plate.cg(CGFloat(1 - u) * 0.7))
        }
    }

    /// Inside the home: bed on the left, the work-from-home desk on the right, door to the street.
    private func drawHouse(_ ctx: CGContext, _ h: CGFloat) {
        let asleep = life.atSpot && life.goal == .sleep
        let working = life.atSpot && life.goal == .work
        ctx.fill(CGRect(x: 0, y: 0, width: W, height: h), C.bedroomWall.cg())
        drawWindow(ctx, CGRect(x: 8, y: gy + 6, width: 16, height: h - gy - 9), skyline: false)
        ctx.fill(CGRect(x: 0, y: 0, width: W, height: gy), C.bedFrame.mix(C.eye, 0.3).cg())
        drawDoor(ctx, centerX: CGFloat(Place.house.doorX))

        // nightstand + lamp
        ctx.fill(CGRect(x: 28, y: gy, width: 6, height: 5), C.wood.cg())
        ctx.fill(CGRect(x: 30.4, y: gy + 5, width: 1.2, height: 2.4), C.pole.cg())
        ctx.fillPolygon([pt(28.8, gy + 7.4), pt(33.2, gy + 7.4), pt(32.3, gy + 9.4), pt(29.7, gy + 9.4)], C.lamp.cg())
        if !asleep { ctx.fillCircle(pt(31, gy + 8), 5, C.lamp.cg(0.2)) }

        // bed
        let bx: CGFloat = 38
        ctx.fillRound(CGRect(x: bx, y: gy, width: 2, height: 9), 0.8, C.bedFrame.cg())
        ctx.fill(CGRect(x: bx, y: gy, width: 36, height: 3), C.bedFrame.cg())
        ctx.fillRound(CGRect(x: bx + 2, y: gy + 3, width: 34, height: 2), 0.8, C.sheet.cg())
        ctx.fillRound(CGRect(x: bx + 2.8, y: gy + 4.6, width: 6, height: 2.4), 1.1, C.pillow.cg())

        drawAquarium(ctx, CGRect(x: 50, y: h - 7.5, width: 22, height: 5.5))

        // desk with a laptop, and its chair
        let dx: CGFloat = 98
        ctx.fill(CGRect(x: dx + 1.5, y: gy, width: 1.2, height: 5), C.desk.mix(C.eye, 0.2).cg())
        ctx.fill(CGRect(x: dx + 19.3, y: gy, width: 1.2, height: 5), C.desk.mix(C.eye, 0.2).cg())
        ctx.fill(CGRect(x: dx, y: gy + 5, width: 22, height: 1.2), C.desk.cg())
        ctx.fill(CGRect(x: dx + 5, y: gy + 6.2, width: 9, height: 0.6), C.laptop.cg())
        ctx.fillPolygon([pt(dx + 12.4, gy + 6.6), pt(dx + 14.6, gy + 12.4), pt(dx + 15.4, gy + 12.2), pt(dx + 13.4, gy + 6.6)],
                        C.laptop.cg())
        ctx.fillPolygon([pt(dx + 13, gy + 7.2), pt(dx + 14.8, gy + 11.8), pt(dx + 14.2, gy + 11.8), pt(dx + 12.5, gy + 7.6)],
                        (working ? C.code : C.screen).cg())
        ctx.fillCircle(pt(dx + 18.5, gy + 7.2), 1, C.mug.cg())
        let px: CGFloat = 94
        ctx.fill(CGRect(x: px - 3.3, y: gy + 3.2, width: 1, height: 6), C.chair.cg())
        ctx.fill(CGRect(x: px - 2.5, y: gy + 3.2, width: 5.5, height: 1), C.chair.cg())
        ctx.fill(CGRect(x: px - 0.2, y: gy, width: 1, height: 3.2), C.chair.cg())

        if working {
            let tap = Int(time * 8) % 2 == 0
            drawSeated(ctx, x: px, seat: gy + 4.2, ground: gy,
                       hand: pt(dx + 6 + (tap ? 0 : 1.2), gy + 6.9 + (tap ? 0 : 0.4)))
        }
        guard asleep else {
            ctx.fillRound(CGRect(x: bx + 8, y: gy + 4.2, width: 27, height: 1.6), 0.8, C.blanket.cg())
            if !working { drawWalker(ctx, x: CGFloat(life.x)) }
            return
        }
        ctx.fillCircle(pt(bx + 5.3, gy + 6.6), 2, C.hair.cg())
        ctx.fillCircle(pt(bx + 6.2, gy + 6.3), 1.75, C.skin.cg())
        ctx.stroke([pt(bx + 6.8, gy + 6.4), pt(bx + 7.6, gy + 6.4)], 0.35, C.eye.cg())
        let breath = CGFloat(sin(time * 1.3)) * 0.35
        ctx.fillRound(CGRect(x: bx + 8, y: gy + 4.2, width: 27, height: 3.4 + breath), 1.4, C.blanket.cg())

        drawNightTint(ctx, CGRect(x: 0, y: 0, width: W, height: h), strength: 0.3)
        for i in 0..<3 {
            let u = (time * 0.35 + Double(i) / 3).truncatingRemainder(dividingBy: 1)
            let z = NSAttributedString(string: "z", attributes: [
                .font: NSFont.systemFont(ofSize: 4 + CGFloat(u) * 3, weight: .bold),
                .foregroundColor: NSColor.white.withAlphaComponent(CGFloat(1 - u)),
            ])
            z.draw(at: NSPoint(x: bx + 8 + CGFloat(u) * 9, y: gy + 7 + CGFloat(u) * 7))
        }
    }

    /// The wall aquarium: one of each species in the fish book swims in it.
    private func drawAquarium(_ ctx: CGContext, _ tank: CGRect) {
        ctx.fillRound(tank.insetBy(dx: -0.8, dy: -0.8), 1, C.windowFrame.cg())
        ctx.fill(tank, C.water.mix(C.glass, 0.35).cg())
        ctx.fill(CGRect(x: tank.minX, y: tank.minY, width: tank.width, height: 0.9), C.bun.mix(C.plate, 0.4).cg())
        ctx.saveGState()
        ctx.clip(to: tank)
        let collected = Fish.allCases.filter { life.fishCaught[$0.rawValue, default: 0] > 0 }
        for (i, fish) in collected.enumerated() {
            let phase = time * (0.35 + Double(i) * 0.07) + Double(i) * 1.7
            let x = tank.minX + 2 + CGFloat((sin(phase) + 1) / 2) * (tank.width - 4)
            let y = tank.minY + 1.8 + CGFloat(i % 3) * 1.2 + CGFloat(sin(phase * 2.3)) * 0.2
            drawFish(ctx, fish, at: pt(x, y), length: fish == .koi ? 3.4 : 2.8, facing: cos(phase) >= 0 ? 1 : -1)
        }
        let bubble = CGFloat((time * 0.4).truncatingRemainder(dividingBy: 1))
        ctx.fillCircle(pt(tank.maxX - 2, tank.minY + 1 + bubble * (tank.height - 1.5)), 0.35, C.plate.cg(0.7))
        ctx.restoreGState()
    }

    /// A classroom. The chalkboard keeps one tally mark per hour studied.
    private func drawSchool(_ ctx: CGContext, _ h: CGFloat) {
        let studying = life.atSpot && life.goal == .study
        ctx.fill(CGRect(x: 0, y: 0, width: W, height: h), C.schoolWall.cg())
        ctx.fill(CGRect(x: 0, y: 0, width: W, height: gy), C.officeFloor.cg())
        drawDoor(ctx, centerX: CGFloat(Place.school.doorX))
        drawWindow(ctx, CGRect(x: 126, y: gy + 6, width: 16, height: h - gy - 9), skyline: false)

        // chalkboard with the tally of hours studied
        let board = CGRect(x: 64, y: gy + 5, width: 54, height: h - gy - 7)
        ctx.fill(board.insetBy(dx: -1, dy: -1), C.wood.cg())
        ctx.fill(board, C.board.cg())
        let marks = min(Int(life.studyHours), Int(Life.studyHoursNeeded))
        for i in 0..<marks {
            let group = CGFloat(i / 5), inGroup = CGFloat(i % 5)
            let x = board.minX + 3 + group * 9 + inGroup * 1.5
            if i % 5 == 4 {
                ctx.stroke([pt(x - 6.4, board.maxY - 5.6), pt(x + 0.4, board.maxY - 2.2)], 0.4, C.chalk.cg())
            } else {
                ctx.stroke([pt(x, board.maxY - 6), pt(x, board.maxY - 2)], 0.4, C.chalk.cg())
            }
        }
        // a few lines of "notes"; while studying, a new line is being written
        for row in 0..<2 {
            let full: CGFloat = row == 0 ? 30 : 22
            let width = studying && row == 1 ? full * CGFloat(time.truncatingRemainder(dividingBy: 4) / 4) : full
            ctx.fill(CGRect(x: board.minX + 3, y: board.minY + 2 + CGFloat(1 - row) * 2.4, width: width, height: 0.5),
                     C.chalk.cg(0.8))
        }

        // student desk + chair
        let dx: CGFloat = 50
        ctx.fill(CGRect(x: dx + 6, y: gy, width: 1.2, height: 5), C.desk.mix(C.eye, 0.2).cg())
        ctx.fill(CGRect(x: dx, y: gy + 5, width: 12, height: 1), C.desk.cg())
        ctx.fill(CGRect(x: dx + 2, y: gy + 6, width: 5, height: 0.5), C.plate.cg())   // notebook
        let px = CGFloat(life.spot(for: .study).x)
        ctx.fill(CGRect(x: px - 3.3, y: gy + 3.2, width: 1, height: 6), C.chair.cg())
        ctx.fill(CGRect(x: px - 2.5, y: gy + 3.2, width: 5.5, height: 1), C.chair.cg())
        ctx.fill(CGRect(x: px - 0.2, y: gy, width: 1, height: 3.2), C.chair.cg())
        if studying {
            let write = CGFloat(sin(time * 5)) * 0.8
            drawSeated(ctx, x: px, seat: gy + 4.2, ground: gy, hand: pt(dx + 4 + write, gy + 6.6))
        } else {
            drawWalker(ctx, x: CGFloat(life.x))
        }
    }

    // MARK: Out of town

    private func drawRoad(_ ctx: CGContext, _ h: CGFloat) {
        drawSky(ctx, h)
        let scroll = CGFloat(life.x)

        // far hills
        let hillOffset = scroll * 0.12
        ctx.move(to: pt(0, gy))
        for x in stride(from: CGFloat(0), through: W, by: 3) {
            let wx = x + hillOffset
            ctx.addLine(to: pt(x, gy + 6 + 2.5 * sin(wx * 0.06) + 1.5 * sin(wx * 0.17)))
        }
        ctx.addLine(to: pt(W, gy))
        ctx.closePath()
        ctx.setFillColor(C.hillFar.cg())
        ctx.fillPath()

        drawBuildings(ctx, offset: scroll * 0.35, lights: false)

        // road
        ctx.fill(CGRect(x: 0, y: 0, width: W, height: gy + 1), C.asphalt.cg())
        let dashOffset = scroll.truncatingRemainder(dividingBy: 14)
        for i in 0...Int(W / 14) + 1 {
            ctx.fill(CGRect(x: CGFloat(i) * 14 - dashOffset, y: 1.6, width: 6, height: 0.7), C.dash.cg())
        }

        // lamp posts
        let lampOffset = scroll.truncatingRemainder(dividingBy: 60)
        let lamps = (0...3).map { CGFloat($0) * 60 - lampOffset + 20 }
        for x in lamps {
            ctx.fill(CGRect(x: x, y: gy + 1, width: 0.8, height: 10), C.pole.cg())
            ctx.fill(CGRect(x: x, y: gy + 10.4, width: 3, height: 0.7), C.pole.cg())
            ctx.fill(CGRect(x: x + 2, y: gy + 9.8, width: 1.5, height: 0.8), C.pole.cg())
        }

        let carX: CGFloat = 58
        let bump: CGFloat = Int(time * 6) % 5 == 0 ? 0.35 : 0
        drawCar(ctx, x: carX, ground: gy - 1.2 + bump, wheelAngle: -Double(scroll) * 0.3, driver: true)

        drawNightTint(ctx, CGRect(x: 0, y: 0, width: W, height: h))
        guard night > 0.2 else { return }
        drawBuildings(ctx, offset: scroll * 0.35, lights: true)
        for x in lamps {
            ctx.fillCircle(pt(x + 2.7, gy + 9.4), 3, C.lamp.cg(0.25 * night))
            ctx.fill(CGRect(x: x + 2, y: gy + 9.8, width: 1.5, height: 0.8), C.lamp.cg(night))
        }
        drawHeadlights(ctx, carX: carX, ground: gy - 1.2, facing: 1)
    }

    /// City blocks scrolling behind the road; `lights` draws only their lit windows.
    private func drawBuildings(_ ctx: CGContext, offset: CGFloat, lights: Bool) {
        let spacing: CGFloat = 17
        let first = Int(floor(offset / spacing))
        for k in first...(first + Int(W / spacing) + 1) {
            let seed = abs(k &* 7919) % 97
            let x = CGFloat(k) * spacing - offset
            let width = 11 + CGFloat(seed % 5)
            let height = 6 + CGFloat(seed % 7)
            if lights {
                var row: CGFloat = 0
                while 2.5 + row * 2.5 < height - 1 {
                    for col in 0..<3 where (seed + Int(row) * 3 + col) % 3 != 0 {
                        ctx.fill(CGRect(x: x + 2 + CGFloat(col) * 3.4, y: gy + 2.5 + row * 2.5, width: 1.3, height: 1.3),
                                 C.lamp.cg(night))
                    }
                    row += 1
                }
            } else {
                ctx.fill(CGRect(x: x, y: gy + 1, width: width, height: height),
                         C.building.mix(C.hillFar, CGFloat(seed % 3) * 0.12).cg())
            }
        }
    }
}

// MARK: - App

final class AppDelegate: NSObject, NSApplicationDelegate {
    private var statusItem: NSStatusItem!
    private var lifeView: LifeView!

    func applicationDidFinishLaunching(_ notification: Notification) {
        statusItem = NSStatusBar.system.statusItem(withLength: LifeView.totalWidth)
        guard let button = statusItem.button else { return }
        button.setAccessibilityLabel("MenuLife")
        lifeView = LifeView(frame: NSRect(x: 0, y: 0, width: LifeView.totalWidth, height: NSStatusBar.system.thickness))
        lifeView.autoresizingMask = [.width, .height]
        lifeView.onMenuRequest = { [weak self] in self?.showMenu() }
        button.addSubview(lifeView)
    }

    func applicationWillTerminate(_ notification: Notification) {
        lifeView?.save()
    }

    private func showMenu() {
        let menu = NSMenu()
        for line in lifeView.statusLines {
            menu.addItem(NSMenuItem(title: line, action: nil, keyEquivalent: ""))
        }
        let book = NSMenuItem(title: "Fish Book", action: nil, keyEquivalent: "")
        book.submenu = NSMenu()
        for fish in Fish.allCases {
            let count = lifeView.life.fishCaught[fish.rawValue, default: 0]
            let title = count > 0 ? "\(fish.name) ×\(count)  ·  $\(fish.price)"
                                  : (fish.nightOnly ? "???  ·  bites at night" : "???")
            book.submenu?.addItem(NSMenuItem(title: title, action: nil, keyEquivalent: ""))
        }
        menu.addItem(.separator())
        menu.addItem(book)
        menu.addItem(.separator())
        let startOver = NSMenuItem(title: "Start Over", action: nil, keyEquivalent: "")
        let confirm = NSMenu()
        confirm.addItem(withTitle: "Erase Save and Start Over", action: #selector(startOverConfirmed),
                        keyEquivalent: "").target = self
        startOver.submenu = confirm
        menu.addItem(startOver)
        menu.addItem(withTitle: "Quit MenuLife", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")

        statusItem.menu = menu
        statusItem.button?.performClick(nil)
        statusItem.menu = nil
    }

    @objc private func startOverConfirmed() { lifeView.startOver() }
}

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.setActivationPolicy(.accessory)
app.run()
