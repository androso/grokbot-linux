# Message a Bot

Send a message (task, question, or instruction) to an existing Bot via chat thread interface. Validates client-server messaging protocol.

## Sub-features

- Open chat thread with a Bot
- Type and send a message
- Bot receives message and responds
- View conversation history
- Attach files or links (if supported)
- Bot status updates during processing

## How to get to it (user POV)

**Prerequisites:** Already logged in, at least one Bot exists (use "Create an Agent" feature first if needed)

From bot list:

1. Click on a Bot name to open its chat thread
2. Chat interface appears (similar to messaging app)
3. Type message in input field at bottom
4. Press Enter or click Send
5. Bot processes message and responds (may take seconds to minutes)

## Driving it with `computerUse`

```python
# 1. From bot list screen
screenshot_1 = computer_use.screenshot()

# 2. Click first bot in list (or specific bot by name)
computer_use.click_text("Verification Bot")  # Or coordinates

# 3. Wait for chat thread to open
time.sleep(1)
screenshot_2 = computer_use.screenshot()
# Verify: Chat interface with message input field

# 4. Click message input field
computer_use.click_text("Message")  # Or click bottom text input

# 5. Type test message
computer_use.type("Hello, please respond with 'OK' to confirm you received this message.")

# 6. Send message
computer_use.press("Enter")
# OR click Send button
# computer_use.click_text("Send")

# 7. Message appears in thread
time.sleep(0.5)
screenshot_3 = computer_use.screenshot()
# Verify: Message visible in chat history

# 8. Wait for bot response (optional, may take 10+ seconds)
time.sleep(15)
screenshot_4 = computer_use.screenshot()
# Check: Bot response appeared below user message

# Success: Message sent and visible in thread
```

## Evidence

- Screenshot of chat thread opened
- User message visible in history after send
- Optional: Bot response (if waiting for it)

## Gotchas

1. **Bot response time:** Bots may take seconds to minutes to respond. Don't wait for response in verification (just confirm message sent successfully).

2. **Message input UI:** May be text field at bottom, or expandable compose area, or modal. Look for input with placeholder like "Message [BotName]".

3. **No bots exist:** If bot list is empty, cannot test messaging. Run "Create an Agent" first.

4. **Network delay:** Sending message requires API call. May briefly show "Sending..." indicator.
