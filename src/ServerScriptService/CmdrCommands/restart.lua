return {
    Name = "restart",
    Aliases = { "startover", "newgame" },
    Description = "A player starts again from zero: village, army, items, clan and trophies. This can't be undone.",
    Group = "Admin",
    Args = {
        {
            Type = "player",
            Name = "Player",
            Description = "Who starts again",
        },
    },
}
