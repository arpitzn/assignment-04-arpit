-- Schema definition for the request-enricher plugin.

local typedefs = require "kong.db.schema.typedefs"

return {
  name = "request-enricher",
  fields = {
    { protocols = typedefs.protocols_http },
    { consumer = typedefs.no_consumer },
    {
      config = {
        type = "record",
        fields = {
          {
            header_prefix = {
              type = "string",
              default = "X-Platform",
              required = true,
            },
          },
          {
            log_enabled = {
              type = "boolean",
              default = true,
            },
          },
        },
      },
    },
  },
}
