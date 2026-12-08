# Conversation suggestions — Apple Intelligence

Conversation reply suggestions now prefer the available Apple on-device language model. Structured FoundationModels generation returns three target-language/Vietnamese pairs. The prompt uses level, scenario and at most six recent turns (700 characters each). Empty transcripts can receive conversation starters. Suggestions remain opt-in; generation runs on enabling, explicit refresh, view appearance with no suggestions, or completed AI replies, never per keystroke.

Existing configured AI remains the fallback when Apple Intelligence is unavailable. Local inference errors leave suggestions intact and offer retry, without silently sending that failed local request to another service. Request identity, cancellation, enabled-state and transcript identity checks prevent stale completion publication.

Actual on-device test passed: three nonempty distinct English responses with Vietnamese meanings for an API-migration scenario, 5.428 seconds. Release build passed (149.58 seconds), installed into /Applications/Trans Tools.app, strict deep signature verification passed. Installed UI generated three English/Vietnamese suggestions and displayed Apple Intelligence as source. Restored suggestions toggle to its original off state. This does not change the primary conversation reply engine.
