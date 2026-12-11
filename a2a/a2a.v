// Package a2a implements typed Agent-to-Agent (A2A) discovery cards, task
// envelopes, HMAC integrity verification, and deterministic in-process routing.
module a2a

import context
import crypto.hmac
import crypto.sha256
import encoding.hex
import json2

const max_envelope_bytes = 512 * 1024

// TaskState enumerates A2A task lifecycle states.
pub enum TaskState {
	submitted
	working
	input_required
	completed
	failed
	canceled
}

// str returns the wire-format task state string.
pub fn (s TaskState) str() string {
	return match s {
		.submitted { 'submitted' }
		.working { 'working' }
		.input_required { 'input-required' }
		.completed { 'completed' }
		.failed { 'failed' }
		.canceled { 'canceled' }
	}
}

fn parse_task_state(raw string) !TaskState {
	return match raw {
		'submitted' { TaskState.submitted }
		'working' { TaskState.working }
		'input-required' { TaskState.input_required }
		'completed' { TaskState.completed }
		'failed' { TaskState.failed }
		'canceled' { TaskState.canceled }
		else { return error('unknown A2A task state `${raw}`') }
	}
}

// AgentSkill describes one advertised capability on an A2A AgentCard.
pub struct AgentSkill {
pub:
	id          string
	name        string
	description string
	tags        []string
}

// AgentCapabilities declares optional A2A transport capabilities.
pub struct AgentCapabilities {
pub:
	streaming                bool
	push_notifications       bool
	state_transition_history bool
}

// AgentCard advertises an agent's identity, endpoint, and skills.
pub struct AgentCard {
pub:
	name               string
	description        string
	url                string
	version            string
	capabilities       AgentCapabilities
	default_input_mode string = 'text/plain'
	skills             []AgentSkill
}

// validate checks required AgentCard invariants.
pub fn (card AgentCard) validate() ! {
	if card.name.trim_space() == '' || card.url.trim_space() == '' {
		return error('AgentCard requires non-empty name and url')
	}
	if card.skills.len == 0 {
		return error('AgentCard requires at least one AgentSkill')
	}
	for skill in card.skills {
		if skill.id.trim_space() == '' || skill.name.trim_space() == '' {
			return error('AgentSkill requires non-empty id and name')
		}
	}
}

// A2APart represents a typed text or JSON data part inside an A2A message.
pub struct A2APart {
pub:
	kind string = 'text'
	text string
	data map[string]json2.Any
}

// A2AMessage carries a role-tagged sequence of parts between agents.
pub struct A2AMessage {
pub:
	role  string
	parts []A2APart
}

// Artifact holds a named output produced by a completed A2A task.
pub struct Artifact {
pub:
	name  string
	parts []A2APart
}

// Task represents the tracked state and artifacts of an A2A unit of work.
pub struct Task {
pub:
	id         string
	context_id string
	state      TaskState
	messages   []A2AMessage
	artifacts  []Artifact
	error_msg  string
}

// TaskEnvelope is a signed JSON-RPC-style A2A task message envelope.
pub struct TaskEnvelope {
pub:
	jsonrpc   string = '2.0'
	id        string
	method    string
	sender    string
	recipient string
	task      Task
	signature string
}

// sign_envelope computes an HMAC-SHA256 signature over the canonical task payload.
pub fn sign_envelope(envelope TaskEnvelope, secret string) !TaskEnvelope {
	if secret.len == 0 {
		return error('signing secret cannot be empty')
	}
	canonical := canonical_envelope_body(envelope)!
	sig := hex.encode(hmac.new(secret.bytes(), canonical.bytes(), sha256.sum, sha256.block_size))
	return TaskEnvelope{
		jsonrpc:   envelope.jsonrpc
		id:        envelope.id
		method:    envelope.method
		sender:    envelope.sender
		recipient: envelope.recipient
		task:      envelope.task
		signature: sig
	}
}

// verify_envelope checks envelope structure and verifies its HMAC-SHA256 signature.
pub fn verify_envelope(envelope TaskEnvelope, secret string) ! {
	if secret.len == 0 {
		return error('verification secret cannot be empty')
	}
	if envelope.signature == '' {
		return error('A2A envelope is missing signature')
	}
	canonical := canonical_envelope_body(envelope)!
	expected := hex.encode(hmac.new(secret.bytes(), canonical.bytes(), sha256.sum, sha256.block_size))
	if !hmac.equal(envelope.signature.bytes(), expected.bytes()) {
		return error('A2A envelope signature verification failed')
	}
}

// encode_envelope validates and serializes a TaskEnvelope to JSON.
pub fn encode_envelope(envelope TaskEnvelope) !string {
	validate_envelope(envelope)!
	encoded := json2.encode(envelope_to_any(envelope), json2.EncoderOptions{})
	if encoded.len > max_envelope_bytes {
		return error('A2A envelope exceeds ${max_envelope_bytes} bytes')
	}
	return encoded
}

// decode_envelope parses and validates a JSON TaskEnvelope.
pub fn decode_envelope(raw string) !TaskEnvelope {
	if raw.len > max_envelope_bytes {
		return error('A2A envelope exceeds ${max_envelope_bytes} bytes')
	}
	obj := (json2.decode[json2.Any](raw, json2.DecoderOptions{}) or {
		return error('invalid A2A envelope JSON: ${err.msg()}')
	}).as_map()
	task_obj := (obj['task'] or { return error('A2A envelope missing task') }).as_map()
	mut msgs := []A2AMessage{}
	if msgs_val := task_obj['messages'] {
		for m in msgs_val.as_array() {
			mm := m.as_map()
			mut parts := []A2APart{}
			for p in (mm['parts'] or { json2.Any([]json2.Any{}) }).as_array() {
				pm := p.as_map()
				parts << A2APart{
					kind: (pm['kind'] or { json2.Any('text') }).str()
					text: (pm['text'] or { json2.Any('') }).str()
					data: if dv := pm['data'] { dv.as_map() } else { map[string]json2.Any{} }
				}
			}
			msgs << A2AMessage{
				role:  (mm['role'] or { json2.Any('') }).str()
				parts: parts
			}
		}
	}
	mut artifacts := []Artifact{}
	if art_val := task_obj['artifacts'] {
		for a in art_val.as_array() {
			am := a.as_map()
			mut parts := []A2APart{}
			for p in (am['parts'] or { json2.Any([]json2.Any{}) }).as_array() {
				pm := p.as_map()
				parts << A2APart{
					kind: (pm['kind'] or { json2.Any('text') }).str()
					text: (pm['text'] or { json2.Any('') }).str()
					data: if dv := pm['data'] { dv.as_map() } else { map[string]json2.Any{} }
				}
			}
			artifacts << Artifact{
				name:  (am['name'] or { json2.Any('') }).str()
				parts: parts
			}
		}
	}
	env := TaskEnvelope{
		jsonrpc:   (obj['jsonrpc'] or { json2.Any('') }).str()
		id:        (obj['id'] or { json2.Any('') }).str()
		method:    (obj['method'] or { json2.Any('') }).str()
		sender:    (obj['sender'] or { json2.Any('') }).str()
		recipient: (obj['recipient'] or { json2.Any('') }).str()
		signature: (obj['signature'] or { json2.Any('') }).str()
		task:      Task{
			id:         (task_obj['id'] or { json2.Any('') }).str()
			context_id: (task_obj['context_id'] or { json2.Any('') }).str()
			state:      parse_task_state((task_obj['state'] or { json2.Any('submitted') }).str())!
			messages:   msgs
			artifacts:  artifacts
			error_msg:  (task_obj['error_msg'] or { json2.Any('') }).str()
		}
	}
	validate_envelope(env)!
	return env
}

fn validate_envelope(env TaskEnvelope) ! {
	if env.jsonrpc != '2.0' {
		return error('A2A envelope jsonrpc must be `2.0`')
	}
	if env.id.trim_space() == '' || env.method.trim_space() == '' || env.task.id.trim_space() == '' {
		return error('A2A envelope requires id, method, and task.id')
	}
}

fn canonical_envelope_body(env TaskEnvelope) !string {
	validate_envelope(env)!
	unsigned := TaskEnvelope{
		...env
		signature: ''
	}
	return json2.encode(envelope_to_any(unsigned), json2.EncoderOptions{})
}

fn envelope_to_any(env TaskEnvelope) json2.Any {
	mut msgs := []json2.Any{cap: env.task.messages.len}
	for m in env.task.messages {
		mut parts := []json2.Any{cap: m.parts.len}
		for p in m.parts {
			parts << json2.Any({
				'kind': json2.Any(p.kind)
				'text': json2.Any(p.text)
				'data': json2.Any(p.data)
			})
		}
		msgs << json2.Any({
			'role':  json2.Any(m.role)
			'parts': json2.Any(parts)
		})
	}
	mut arts := []json2.Any{cap: env.task.artifacts.len}
	for a in env.task.artifacts {
		mut parts := []json2.Any{cap: a.parts.len}
		for p in a.parts {
			parts << json2.Any({
				'kind': json2.Any(p.kind)
				'text': json2.Any(p.text)
				'data': json2.Any(p.data)
			})
		}
		arts << json2.Any({
			'name':  json2.Any(a.name)
			'parts': json2.Any(parts)
		})
	}
	return json2.Any({
		'jsonrpc':   json2.Any(env.jsonrpc)
		'id':        json2.Any(env.id)
		'method':    json2.Any(env.method)
		'sender':    json2.Any(env.sender)
		'recipient': json2.Any(env.recipient)
		'task':      json2.Any({
			'id':         json2.Any(env.task.id)
			'context_id': json2.Any(env.task.context_id)
			'state':      json2.Any(env.task.state.str())
			'messages':   json2.Any(msgs)
			'artifacts':  json2.Any(arts)
			'error_msg':  json2.Any(env.task.error_msg)
		})
		'signature': json2.Any(env.signature)
	})
}

// TaskHandler processes an incoming A2A task envelope and returns the updated Task.
pub type TaskHandler = fn (mut ctx context.Context, envelope TaskEnvelope) !Task

// TaskRouter dispatches A2A envelopes in-process to registered agent cards/handlers.
pub struct TaskRouter {
mut:
	cards    map[string]AgentCard
	handlers map[string]TaskHandler
}

// new_task_router creates an empty offline A2A task router.
pub fn new_task_router() TaskRouter {
	return TaskRouter{}
}

// register_agent registers a validated AgentCard and its task handler.
pub fn (mut router TaskRouter) register_agent(card AgentCard, handler TaskHandler) ! {
	card.validate()!
	router.cards[card.name] = card
	router.handlers[card.name] = handler
}

// dispatch routes a TaskEnvelope to the recipient agent handler.
pub fn (router TaskRouter) dispatch(mut ctx context.Context, envelope TaskEnvelope) !TaskEnvelope {
	ctx_err := ctx.err()
	if ctx_err !is none {
		return ctx_err
	}
	validate_envelope(envelope)!
	handler := router.handlers[envelope.recipient] or {
		return error('unknown A2A recipient `${envelope.recipient}`')
	}
	updated_task := handler(mut ctx, envelope)!
	return TaskEnvelope{
		jsonrpc:   '2.0'
		id:        envelope.id
		method:    envelope.method
		sender:    envelope.recipient
		recipient: envelope.sender
		task:      updated_task
	}
}
