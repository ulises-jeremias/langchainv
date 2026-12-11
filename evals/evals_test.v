module evals

import context
import langchainv.jsonschema

fn test_evals_suite_grades_exact_schema_trajectory_and_budget() {
	schema_def := jsonschema.Definition{
		type_:      .object
		required:   ['answer']
		properties: {
			'answer': jsonschema.Definition{
				type_: .integer
			}
		}
	}
	cases := [
		EvalCase{
			id:              'case-1'
			input:           '6*7'
			expected_output: '{"answer": 42}'
			expected_tools:  ['calculator']
			output_schema:   schema_def
			max_latency_ms:  50
			max_tokens:      100
		},
		EvalCase{
			id:             'case-2'
			input:          'over-budget'
			expected_tools: ['search', 'summarize']
			max_latency_ms: 10
			max_tokens:     50
		},
	]
	target := EvalTargetFunc{
		func: fn (mut _ctx context.Context, input string) !EvalTrace {
			if input == '6*7' {
				return EvalTrace{
					output:      '{"answer": 42}'
					tool_calls:  ['calculator']
					latency_ms:  12
					tokens_used: 32
				}
			}
			return EvalTrace{
				output:      'ok'
				tool_calls:  ['search']
				latency_ms:  25
				tokens_used: 80
			}
		}
	}

	mut ctx := context.background()
	report := evaluate_suite(mut ctx, cases, target, suite_name: 'offline-smoke') or {
		panic(err)
	}
	assert report.total == 2
	assert report.passed == 1
	assert report.failed == 1
	assert report.pass_rate == 0.5
	assert report.results[0].passed
	assert !report.results[1].passed
	assert report.results[1].checks.len == 2
	assert export_report_json(report).contains('offline-smoke')
}

fn test_evals_rejects_empty_suite() {
	mut ctx := context.background()
	target := EvalTargetFunc{
		func: fn (mut _ctx context.Context, _input string) !EvalTrace {
			return EvalTrace{}
		}
	}
	evaluate_suite(mut ctx, []EvalCase{}, target, EvalConfig{}) or {
		assert err.msg().contains('at least one')
		return
	}
	assert false, 'expected empty eval suite to fail'
}
