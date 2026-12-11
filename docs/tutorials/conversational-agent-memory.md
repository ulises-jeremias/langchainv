# Build a conversational ReAct agent with memory

`initialize_agent` can construct the conversational ReAct preset and its
`Executor` together. Choose `.conversational_react` and provide a memory
implementation through `ExecutorOptions`; `chains.call` then loads prior turns
before planning and saves the new input and answer afterward. Use `.react` for
the stateless preset.

This complete example uses an offline model and an in-memory conversation
buffer. It needs no API key or network connection.

See full source in [`code/conversational_react_agent.v`](code/conversational_react_agent.v):

```v
module main

import context
import json2
import langchainv.agents
import langchainv.chains
import langchainv.llms
import langchainv.memory
import langchainv.schema
import langchainv.tools

struct ConversationDemoModel {}

fn (_ ConversationDemoModel) complete(mut _ctx context.Context, prompt string, _options llms.CallOptions) !string {
	if prompt.contains('Human: My name is Ada.') {
		return 'Final Answer: Your name is Ada.'
	}
	return 'Final Answer: I will remember your name.'
}

struct ConversationDemoTool {}

fn (_ ConversationDemoTool) spec() tools.ToolSpec {
	return tools.ToolSpec{
		name:        'echo'
		description: 'Returns its input unchanged'
		parameters:  json2.Any(map[string]json2.Any{})
	}
}

fn (_ ConversationDemoTool) call(mut _ctx context.Context, input string) !string {
	return input
}

fn main() {
	chat_memory := memory.new_conversation_buffer('history', 'input', 'output') or { panic(err) }
	executor := agents.initialize_agent(ConversationDemoModel{}, [ConversationDemoTool{}],
		.conversational_react, agents.ReactOptions{}, agents.ExecutorOptions{
			memory: chat_memory
		}) or { panic(err) }
	mut ctx := context.background()
	first := chains.call(mut ctx, executor, {
		'input': json2.Any('My name is Ada.')
	}) or { panic(err) }
	println((first['output'] or { panic('missing first answer') }).str())
	second := chains.call(mut ctx, executor, {
		'input': json2.Any('What is my name?')
	}) or { panic(err) }
	println((second['output'] or { panic('missing second answer') }).str())
}
```

It prints:

```text
I will remember your name.
Your name is Ada.
```

The fake model returns the second answer only when the prior turn appears in its
prompt. Replace `ConversationDemoModel` with a provider-backed
`llms.CompletionModel` to use a live model. Keep provider credentials outside
source control and check the provider's rate and cost limits before enabling
tool calls.

The constructor accepts a custom `ReactOptions.prompt` and additional input
keys. Include `{history}` in a custom prompt. If an `ExecutorOptions.memory`
implementation uses different input or output keys, configure it to match the
keys passed to `chains.call`.

## Next

- Review [memory policies](conversation-memory.md) before keeping conversation
  history beyond one process.
- Read the [agent guide](https://github.com/vlang-science/langchainv/blob/main/agents/README.md)
  for action limits, tool behavior, callbacks, and executor options.
