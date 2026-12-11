module agents

import context
import json2
import os
import langchainv.llms
import langchainv.schema
import langchainv.security
import langchainv.tools

struct StrictCalcTool {
pub mut:
	calls int
}

fn (_ StrictCalcTool) spec() tools.ToolSpec {
	return tools.ToolSpec{
		name:        'strict_calc'
		description: 'Adds two integers a and b'
		parameters:  json2.Any({
			'type':                 json2.Any('object')
			'required':             json2.Any([json2.Any('a'), json2.Any('b')])
			'additionalProperties': json2.Any(false)
			'properties':           json2.Any({
				'a': json2.Any({
					'type': json2.Any('integer')
				})
				'b': json2.Any({
					'type': json2.Any('integer')
				})
			})
		})
	}
}

fn (t StrictCalcTool) call(mut _ctx context.Context, input string) !string {
	obj := (json2.decode[json2.Any](input, json2.DecoderOptions{}) or {
		return error('invalid JSON input')
	}).as_map()
	a := (obj['a'] or { json2.Any(0) }).int()
	b := (obj['b'] or { json2.Any(0) }).int()
	return '${a + b}'
}

@[heap]
struct StatefulMockState {
mut:
	responses []llms.Response
	messages  [][]schema.Message
}

struct StatefulMockModel {
	state &StatefulMockState
}

fn (model StatefulMockModel) generate_content(mut _ctx context.Context, messages []schema.Message, _options llms.CallOptions) !llms.Response {
	mut state := model.state
	if state.messages.len >= state.responses.len {
		return error('unexpected model call')
	}
	state.messages << messages.clone()
	return state.responses[state.messages.len - 1]
}

fn test_strict_tool_calling_validation_and_policy() {
	mut bad_state := &StatefulMockState{
		responses: [
			llms.Response{
				choices: [llms.Choice{
					tool_calls: [schema.ToolCall{
						id:            'c1'
						call_type:     'function'
						function_call: schema.FunctionCall{
							name:      'strict_calc'
							arguments: '{"a": 3}'
						}
					}]
				}]
			},
		]
	}
	strict_agent := new_tool_calling_agent(StatefulMockModel{ state: bad_state }, [
		StrictCalcTool{},
	], ToolCallingAgentOptions{
		input_keys:             ['question']
		strict_tool_validation: true
		tool_policy:            security.ToolCallPolicy{
			allowed_tools:       ['strict_calc']
			require_json_object: true
		}
	}) or { panic(err) }

	mut ctx := context.background()
	strict_agent.plan(mut ctx, [], {
		'question': 'add 3'
	}, llms.CallOptions{}) or {
		assert err.msg().contains('schema validation failed')
		return
	}
	assert false, 'expected missing required property `b` to fail strict validation'
}

fn test_stateful_executor_sqlite_pause_and_idempotent_resume() {
	db_path := os.join_path(os.temp_dir(), 'langchainv_stateful_${os.getpid()}.sqlite')
	defer {
		os.rm(db_path) or {}
	}
	mut store := new_sqlite_checkpoint_store(db_path, 0) or { panic(err) }
	defer {
		store.close() or {}
	}
	mut model_state := &StatefulMockState{
		responses: [
			llms.Response{
				choices: [llms.Choice{
					tool_calls: [schema.ToolCall{
						id:            'step-1'
						call_type:     'function'
						function_call: schema.FunctionCall{
							name:      'strict_calc'
							arguments: '{"a": 20, "b": 22}'
						}
					}]
				}]
			},
			llms.Response{
				choices: [llms.Choice{
					content: 'The sum is 42.'
				}]
			},
		]
	}
	agent := new_tool_calling_agent(StatefulMockModel{ state: model_state }, [
		StrictCalcTool{},
	], ToolCallingAgentOptions{
		input_keys:             ['question']
		strict_tool_validation: true
	}) or { panic(err) }

	mut paused_exec := new_stateful_executor(agent, store,
		executor:          ExecutorOptions{ max_iterations: 4 }
		pause_after_steps: 1
	) or { panic(err) }
	mut ctx := context.background()
	first := paused_exec.run(mut ctx, 'run-42', 'thread-1', {
		'question': json2.Any('20 + 22?')
	}) or { panic(err) }
	assert first.status == .paused
	assert first.steps.len == 1
	assert first.steps[0].observation == '42'
	assert first.completed_step_keys.len == 1

	mut resume_exec := new_stateful_executor(agent, store,
		executor: ExecutorOptions{ max_iterations: 4 }
	) or { panic(err) }
	final_state := resume_exec.resume(mut ctx, 'run-42') or { panic(err) }
	assert final_state.status == .completed
	assert (final_state.outputs['output'] or { panic('missing output') }) == json2.Any('The sum is 42.')
	assert model_state.messages.len == 2
}

fn test_checkpoint_tampering_fails_checksum_verification() {
	state := AgentState{
		run_id:    'run-tamper'
		thread_id: 't1'
		status:    .running
	}
	encoded := encode_agent_state(state)
	tampered := encoded.replace('run-tamper', 'run-evil')
	decode_agent_state(tampered) or {
		assert err.msg().contains('checksum mismatch')
		return
	}
	assert false, 'expected tampered checkpoint to fail integrity check'
}
