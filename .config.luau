return {
	luau = {
		languagemode = "strict",
		aliases = {
			lute = "~/.lute/typedefs/1.0.1/lute",
			std = "~/.lute/typedefs/1.0.1/std",
			pkg = "./Packages",
			lpm = "./.lpm",
			repo = ".",
		},
	},
	lute = {
		lint = {
			ruleconfigs = {
				if_same_then_else = {
					off = false,
				},
			},
		},
	},
}
