# Everything that sends data to an AI model or lets one in: the chat, the assistant's settings, the
# reviews and suggestions, and the MCP server with the sign-in only its clients use. Off, no provider
# is built even if a key is set. The classifier of categories is not part of it: it counts words here,
# on this server.
AiFeatures = FeatureSwitch.new(
  "AI_ENABLED",
  paths: %r{\A/(
    chats|chat_reservation|api/v1/chats|bills/ai_review|rules/clear_ai_cache|
    settings/(ai_prompts|llm_usage|mcp)|admin/system_health/(ai_status|verify_worker_ai)|
    mcp|register|\.well-known/oauth-(protected-resource|authorization-server)
  )(/|\.|\z)}x
)
