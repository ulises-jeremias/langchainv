module structured

import context
import langchainv.jsonschema
import langchainv.llms
import langchainv.llms.fake
import langchainv.schema

struct ExtractedPerson {
	name string
	age  int
}

fn person_schema() jsonschema.Definition {
	return jsonschema.Definition{
		type_:                 .object
		required:              ['name', 'age']
		additional_properties: false
		properties:            {
			'name': jsonschema.Definition{
				type_:      .string
				min_length: 1
			}
			'age':  jsonschema.Definition{
				type_:   .integer
				minimum: 0
			}
		}
	}
}

fn test_structured_parser_repairs_fences_and_trailing_commas() {
	parser := new_structured_parser(schema: person_schema()) or { panic(err) }
	raw := 'Here is the result:\n```json\n{"name": "Ada", "age": 36,}\n```\nDone.'
	res := parser.parse_and_validate(raw) or { panic(err) }
	assert res.repaired
	assert res.raw_json == '{"name": "Ada", "age": 36}'

	person := parser.parse_typed[ExtractedPerson](raw) or { panic(err) }
	assert person.name == 'Ada'
	assert person.age == 36
}

fn test_structured_parser_rejects_schema_mismatch() {
	parser := new_structured_parser(schema: person_schema()) or { panic(err) }
	parser.parse_and_validate('{"name": "Ada", "age": -5}') or {
		assert err.msg().contains('$.age')
		return
	}
	assert false, 'expected negative age to fail schema validation'
}

fn test_generate_with_repair_retries_until_valid() {
	parser := new_structured_parser(
		schema:      person_schema()
		max_retries: 2
	) or { panic(err) }
	model := fake.new_fake_llm([
		'{"name": "Ada"}',
		'{"name": "Ada", "age": 36}',
	])
	mut ctx := context.background()
	res := parser.generate_with_repair(mut ctx, model, [
		schema.text_message(.human, 'Extract Ada, 36'),
	], llms.CallOptions{}) or { panic(err) }
	assert res.attempts == 2
	assert res.value.as_map()['name']!.str() == 'Ada'
}

fn test_generate_with_repair_fails_after_exhausting_retries() {
	parser := new_structured_parser(
		schema:      person_schema()
		max_retries: 1
	) or { panic(err) }
	model := fake.new_fake_llm([
		'not json at all',
		'still not json',
	])
	mut ctx := context.background()
	parser.generate_with_repair(mut ctx, model, [
		schema.text_message(.human, 'Extract Ada'),
	], llms.CallOptions{}) or {
		assert err.msg().contains('failed after 2 attempt(s)')
		return
	}
	assert false, 'expected retry exhaustion error'
}
