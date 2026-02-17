-- request-enricher: Custom Kong plugin
-- Injects platform headers, logs structured request metadata,
-- and performs lightweight token-claim validation.

local plugin = {
  PRIORITY = 800,
  VERSION  = "1.0.0",
}

--------------------------------------------------------------------
-- Utility: get current time in milliseconds
--------------------------------------------------------------------
local function now_ms()
  return ngx.now() * 1000
end

--------------------------------------------------------------------
-- ACCESS phase — runs before the request is proxied upstream
--------------------------------------------------------------------
function plugin:access(conf)
  local prefix = conf.header_prefix or "X-Platform"
  local req    = kong.request

  -- Inject tracing / platform headers
  local request_id = kong.request.get_header("X-Request-ID")
    or string.format("%s-%s", ngx.var.pid, now_ms())

  kong.service.request.set_header(prefix .. "-Request-Id",  request_id)
  kong.service.request.set_header(prefix .. "-Gateway",     "kong")
  kong.service.request.set_header(prefix .. "-Timestamp",   ngx.utctime())
  kong.service.request.set_header(prefix .. "-Client-IP",   kong.client.get_ip())

  -- Store start time for latency calculation in log phase
  kong.ctx.plugin.start_time = now_ms()

  -- Lightweight claim inspection (if Authorization header present)
  local auth = req.get_header("Authorization")
  if auth and auth:sub(1, 7) == "Bearer " then
    -- Decode JWT payload (base64) without crypto verification —
    -- real verification is done by the Kong JWT plugin.
    local token = auth:sub(8)
    local parts = {}
    for part in token:gmatch("[^%.]+") do
      parts[#parts + 1] = part
    end
    if #parts == 3 then
      local payload_b64 = parts[2]
      -- Pad base64
      local rem = #payload_b64 % 4
      if rem > 0 then payload_b64 = payload_b64 .. ("="):rep(4 - rem) end
      local ok, payload_json = pcall(ngx.decode_base64, payload_b64)
      if ok and payload_json then
        local cjson = require("cjson.safe")
        local payload = cjson.decode(payload_json)
        if payload and payload.username then
          kong.service.request.set_header(prefix .. "-Authenticated-User", payload.username)
        end
      end
    end
  end

  -- Structured logging
  if conf.log_enabled then
    kong.log.info(string.format(
      "[request-enricher] method=%s path=%s ip=%s request_id=%s",
      req.get_method(),
      req.get_path(),
      kong.client.get_ip(),
      request_id
    ))
  end
end

--------------------------------------------------------------------
-- HEADER_FILTER phase — runs after upstream response headers
--------------------------------------------------------------------
function plugin:header_filter(conf)
  local prefix = conf.header_prefix or "X-Platform"

  -- Add response headers for observability
  kong.response.set_header(prefix .. "-Powered-By", "Kong API Gateway")

  -- Calculate and inject upstream latency
  if kong.ctx.plugin.start_time then
    local latency = now_ms() - kong.ctx.plugin.start_time
    kong.response.set_header(prefix .. "-Upstream-Latency-Ms", string.format("%.0f", latency))
  end
end

--------------------------------------------------------------------
-- LOG phase — runs after the response is sent to the client
--------------------------------------------------------------------
function plugin:log(conf)
  if not conf.log_enabled then return end

  local req  = kong.request
  local resp = kong.response
  local start = kong.ctx.plugin.start_time or 0
  local total = now_ms() - start

  kong.log.info(string.format(
    "[request-enricher] method=%s path=%s status=%d latency_ms=%.0f ip=%s",
    req.get_method(),
    req.get_path(),
    resp.get_status(),
    total,
    kong.client.get_ip()
  ))
end

return plugin
