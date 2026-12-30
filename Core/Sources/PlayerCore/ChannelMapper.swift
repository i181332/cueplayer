public enum ChannelMapper {
    // 返す数は必ず deviceChannels。
    public static func map(
        _ commands: [ActuatorCommand]?, deviceChannels: Int, swap: Bool, idle: ActuatorCommand
    ) -> [ActuatorCommand] {
        let count = max(deviceChannels, 0)
        guard let commands else { return Array(repeating: idle, count: count) }
        if commands.count == 1 {
            return Array(repeating: commands[0], count: count)
        }
        if commands.count == 2, count == 1 || count == 2 {
            let ordered = swap ? [commands[1], commands[0]] : commands
            return Array(ordered.prefix(count))
        }
        let taken = Array(commands.prefix(count))
        return taken + Array(repeating: idle, count: count - taken.count)
    }
}
