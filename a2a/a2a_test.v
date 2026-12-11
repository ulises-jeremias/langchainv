module a2a

import context

fn test_a2a_card_envelope_signing_and_dispatch() {
	card := AgentCard{
		name:        'retriever-agent'
		description: 'Answers grounded RAG queries'
		url:         'https://agents.local/retriever'
		version:     '0.2.0'
		skills:      [
			AgentSkill{
				id:          'rag-search'
				name:        'RAG Search'
				description: 'Searches indexed knowledge'
				tags:        ['rag', 'search']
			},
		]
	}
	mut router := new_task_router()
	router.register_agent(card, fn (mut _ctx context.Context, env TaskEnvelope) !Task {
		return Task{
			id:         env.task.id
			context_id: env.task.context_id
			state:      .completed
			artifacts:  [
				Artifact{
					name:  'answer'
					parts: [A2APart{
						kind: 'text'
						text: 'verified answer'
					}]
				},
			]
		}
	}) or { panic(err) }

	env := TaskEnvelope{
		id:        'req-1'
		method:    'tasks/send'
		sender:    'planner-agent'
		recipient: 'retriever-agent'
		task:      Task{
			id:         'task-1'
			context_id: 'ctx-1'
			state:      .submitted
			messages:   [
				A2AMessage{
					role:  'user'
					parts: [A2APart{
						kind: 'text'
						text: 'Find QEC docs'
					}]
				},
			]
		}
	}
	signed := sign_envelope(env, 'shared-hmac-secret') or { panic(err) }
	encoded := encode_envelope(signed) or { panic(err) }
	decoded := decode_envelope(encoded) or { panic(err) }
	verify_envelope(decoded, 'shared-hmac-secret') or { panic(err) }

	mut ctx := context.background()
	reply := router.dispatch(mut ctx, decoded) or { panic(err) }
	assert reply.task.state == .completed
	assert reply.task.artifacts[0].parts[0].text == 'verified answer'
}

fn test_a2a_rejects_tampered_envelope_signature() {
	env := TaskEnvelope{
		id:     'req-2'
		method: 'tasks/send'
		task:   Task{
			id:    'task-2'
			state: .submitted
		}
	}
	signed := sign_envelope(env, 'secret-1') or { panic(err) }
	tampered := TaskEnvelope{
		...signed
		recipient: 'attacker'
	}
	verify_envelope(tampered, 'secret-1') or {
		assert err.msg().contains('signature verification failed')
		return
	}
	assert false, 'expected tampered A2A envelope to fail verification'
}
