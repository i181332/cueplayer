public enum ScriptCursor {
    // time <= t の最後の行。無ければ nil。
    public static func index(at t: Double, in script: Script) -> Int? {
        var low = 0
        var high = script.rows.count
        while low < high {
            let middle = (low + high) / 2
            if script.rows[middle].time <= t {
                low = middle + 1
            } else {
                high = middle
            }
        }
        return low == 0 ? nil : low - 1
    }
}
