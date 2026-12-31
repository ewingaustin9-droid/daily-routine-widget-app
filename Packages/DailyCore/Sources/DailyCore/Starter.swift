import Foundation

public enum Starter {
    /// An ordinary, fully editable routine offered on first launch.
    public static func routine(today: Day) -> (routine: Routine, tasks: [RoutineTask]) {
        let routine = Routine(name: "Daily routine")
        let rows: [(Int, String, String, String)] = [
            (420, "Wake up", "Rest", "sunrise"),
            (425, "Drink water", "Health", "drop"),
            (435, "Morning hygiene", "Health", "shower"),
            (450, "Lift weights", "Training", "dumbbell"),
            (540, "Breakfast", "Food", "fork.knife"),
            (555, "Supplements", "Health", "pills"),
            (600, "Focused studying", "Study", "book.closed"),
            (720, "Lunch", "Food", "fork.knife"),
            (780, "Russian practice", "Study", "character.bubble"),
            (900, "Walk", "Training", "figure.walk"),
            (960, "Cardio", "Training", "figure.run"),
            (1080, "Dinner", "Food", "fork.knife"),
            (1200, "Russian review", "Study", "character.bubble"),
            (1260, "Prepare for tomorrow", "Home", "checklist"),
            (1290, "Read", "Rest", "book"),
            (1320, "Put phone away", "Rest", "iphone.slash"),
            (1350, "Sleep", "Rest", "moon"),
        ]
        return (routine, rows.enumerated().map { order, row in
            RoutineTask(routineID: routine.id, name: row.1, minute: row.0, category: row.2, symbol: row.3,
                        schedule: Schedule(start: today), order: order)
        })
    }
}
