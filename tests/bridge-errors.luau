local fs = require("@lune/fs")
local luau = require("@lune/luau")
local serde = require("@lune/serde")

local function source(value: any)
	return function(...: any)
		if select("#", ...) > 0 then
			value = ...
		end
		return value
	end
end

local failure: string? = "Request to private/reserved IP addresses is not allowed"
local requests = {}
local savedPort = nil
local modules = { ["./vide"] = { source = source }, ["./Types"] = {} }
local code = fs.readFile("src/Bridge.luau"):gsub("%f[%w]const%f[%W]", "local")
local Bridge = luau.load(code, { environment = {
	require = function(name: string)
		return assert(modules[name])
	end,
	game = { GetService = function(_: any, name: string)
		assert(name == "HttpService")
		return {
			RequestAsync = function(_: any, options: any)
				table.insert(requests, options)
				if failure then
					error(failure, 0)
				end
				if options.Url == "http://localhost:49999/status" then
					error("HttpError: ConnectFail", 0)
				end
				return { Success = true, StatusCode = 200, Body = '{"version":"test"}' }
			end,
			JSONDecode = function(_: any, value: string)
				return serde.decode("json", value)
			end,
		}
	end },
	task = { spawn = function(_: any) end },
} })()
local bridge = Bridge.create({
	GetSetting = function(_: any, _: string)
		return nil
	end,
	SetSetting = function(_: any, key: string, value: number)
		assert(key == "PrismPort")
		savedPort = value
	end,
})

for _, case in {
	{ message = "Request to private/reserved IP addresses is not allowed", reason = "privateAddress" },
	{ message = "Plugin permission denied", reason = "permission" },
	{ message = "Http requests are not enabled", reason = "permission" },
	{ message = "HttpError: ConnectFail" },
} do
	failure = case.message
	bridge.refresh()
	assert(bridge.lastError() == failure)
	assert(bridge.httpBlockReason() == case.reason, case.message)
end

for _, options in requests do
	assert(options.Url == "http://localhost:47821/status")
	assert(options.Method == "GET")
	assert(options.Headers["X-Prism"] == "1")
end

failure = nil
bridge.refresh()
assert(bridge.connected())
assert(bridge.lastError() == nil and bridge.httpBlockReason() == nil)

bridge.setPort(49999)
requests = {}
bridge.refresh()
assert(requests[1].Url == "http://localhost:49999/status")
assert(requests[2].Url == "http://localhost:47821/status")
assert(bridge.connected() and bridge.port() == 47821 and savedPort == 47821)
assert(bridge.lastError() == nil and bridge.httpBlockReason() == nil)

print("Bridge error classification, recovery, localhost requests and stale port fallback passed")
