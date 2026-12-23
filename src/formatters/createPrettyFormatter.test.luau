local expect = require("@std/test/assert")
local test = require("@std/test")

local LogLevel = require("@root/core/LogLevel")
local createFakePlatform = require("@root/testing/createFakePlatform")
local createPrettyFormatter = require("@root/formatters/createPrettyFormatter")

test.suite("PrettyFormatter", function(suite)
	suite:case("renders the level and message without decorations by default", function()
		local fake = createFakePlatform()
		local formatter = createPrettyFormatter(fake.platform)

		local line = formatter.format({
			timestamp = 1750000000,
			level = LogLevel.Info,
			name = "test",
			args = table.pack("hello"),
		})

		expect.eq(line, "[info] hello")
	end)

	suite:case("applies middleware in order", function()
		local fake = createFakePlatform()
		local formatter = createPrettyFormatter(fake.platform, {
			middleware = {
				function(line)
					return `before {line}`
				end,
				function(line)
					return `{line} after`
				end,
			},
		})

		local line = formatter.format({
			timestamp = 1750000000,
			level = LogLevel.Info,
			name = "test",
			args = table.pack("hello"),
		})

		expect.eq(line, "before [info] hello after")
	end)

	suite:case("gives middleware the record and color-aware styles", function()
		local fake = createFakePlatform()
		local formatter = createPrettyFormatter(fake.platform, {
			color = true,
			middleware = {
				function(line, context)
					local name = context.style(context.platform.styles.dim)(`[{context.record.name}]`)
					return `{name} {line}`
				end,
			},
		})

		local line = formatter.format({
			timestamp = 1750000000,
			level = LogLevel.Err,
			name = "test",
			args = table.pack("hello"),
		})

		expect.eq(line, "<dim>[test]</dim> <err>[err]</err> hello")
	end)

	suite:case("joins varargs with spaces, including non-strings", function()
		local fake = createFakePlatform()
		local formatter = createPrettyFormatter(fake.platform)

		local line = formatter.format({
			timestamp = 1750000000,
			level = LogLevel.Info,
			name = "test",
			args = table.pack("loaded", 3, true),
		})

		expect.eq(line, "[info] loaded 3 true")
	end)

	suite:case("renders nil arguments explicitly", function()
		local fake = createFakePlatform()
		local formatter = createPrettyFormatter(fake.platform)

		local line = formatter.format({
			timestamp = 1750000000,
			level = LogLevel.Info,
			name = "test",
			args = table.pack("value:", nil),
		})

		expect.eq(line, "[info] value: nil")
	end)

	suite:case("pretty-prints table arguments via the platform", function()
		local fake = createFakePlatform()
		local formatter = createPrettyFormatter(fake.platform)

		local line = formatter.format({
			timestamp = 1750000000,
			level = LogLevel.Info,
			name = "test",
			args = table.pack({ port = 8080 }),
		})

		expect.strContains(line, "port = 8080")
	end)

	suite:case("appends fields after the message", function()
		local fake = createFakePlatform()
		local formatter = createPrettyFormatter(fake.platform)

		local line = formatter.format({
			timestamp = 1750000000,
			level = LogLevel.Info,
			name = "test",
			args = table.pack("hello"),
			fields = { requestId = "abc" },
		})

		expect.strContains(line, 'requestId = "abc"')
	end)

	suite:case("styles by level only when color is on", function()
		local fake = createFakePlatform()
		local plain = createPrettyFormatter(fake.platform)
		local colored = createPrettyFormatter(fake.platform, { color = true })

		-- The fake platform's color is false, so styling defaults off.
		expect.never.strContains(
			plain.format({
				timestamp = 1750000000,
				level = LogLevel.Info,
				name = "test",
				args = table.pack("hello"),
			}),
			"<info>"
		)
		expect.strContains(
			colored.format({
				timestamp = 1750000000,
				level = LogLevel.Err,
				name = "test",
				args = table.pack("hello"),
			}),
			"<err>[err]</err>"
		)
	end)

	suite:case("dims fields when color is on", function()
		local fake = createFakePlatform()
		local formatter = createPrettyFormatter(fake.platform, { color = true })

		local line = formatter.format({
			timestamp = 1750000000,
			level = LogLevel.Info,
			name = "test",
			args = table.pack("hello"),
			fields = { a = 1 },
		})

		expect.strContains(line, "<dim>{")
	end)
end)
