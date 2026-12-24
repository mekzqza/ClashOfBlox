return {
    Name = "erasedata",
    Aliases = { "forgetplayer" },
    Description = "Deletes everything the game has saved about a player. This can't be undone.",
    Group = "Admin",
    Args = {
        {
            Type = "positiveInteger",
            Name = "UserId",
            Description = "The user id of the player, who must not be in the game",
        },
    },
}
