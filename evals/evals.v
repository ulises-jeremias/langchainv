// Package evals provides deterministic offline evaluation graders for exact match,
// JSON Schema compliance, tool-call trajectories, and latency/token budgets.
module evals

import context
import json2
import langchainv.jsonschema

// EvalCase defines one evaluation test case and its grading assertions.
pub struct EvalCase {
pub:
	id               string
	input            string
	expected_output  string
	expected_tools   []string
	output_schema    ?jsonschema.Definition
	max_latency_ms   i64
	max_tokens       int
	case_insensitive bool
}

// EvalTrace holds the observed output, tool calls, latency, and token usage.
pub struct EvalTrace {
pub:
	output      string
	tool_calls  []string
	latency_ms  i64
	tokens_used int
}

// EvalTarget runs an input prompt and produces an EvalTrace.
pub interface EvalTarget {
	run(mut ctx context.Context, input string) !EvalTrace
}

// EvalTargetFunc adapts a function into an EvalTarget.
pub struct EvalTargetFunc {
pub:
	func fn (mut context.Context, string) !EvalTrace = unsafe { nil }
}

// run calls the wrapped evaluation function.
pub fn (f EvalTargetFunc) run(mut ctx context.Context, input string) !EvalTrace {
	if f.func == unsafe { nil } {
		return error('EvalTargetFunc has nil function')
	}
	return f.func(mut ctx, input)
}

// GradeCheck captures the outcome of one deterministic grader on an EvalCase.
pub struct GradeCheck {
pub:
	grader string
	passed bool
	score  f64
	reason string
}

// CaseResult holds all grader checks and aggregate pass/score for one EvalCase.
pub struct CaseResult {
pub:
	case_id     string
	passed      bool
	score       f64
	latency_ms  i64
	tokens_used int
	checks      []GradeCheck
}

// EvalReport summarizes an evaluation suite run.
pub struct EvalReport {
pub:
	suite_name      string
	total           int
	passed          int
	failed          int
	pass_rate       f64
	mean_score      f64
	mean_latency_ms f64
	total_tokens    int
	results         []CaseResult
}

// EvalConfig configures suite-level evaluation behavior.
@[params]
pub struct EvalConfig {
pub:
	suite_name              string = 'default'
	strict_trajectory_order bool   = true
	exact_match_required    bool   = true
}

// grade_exact_match checks whether actual output matches expected output.
pub fn grade_exact_match(actual string, expected string, case_insensitive bool) GradeCheck {
	lhs := if case_insensitive { actual.trim_space().to_lower() } else { actual.trim_space() }
	rhs := if case_insensitive { expected.trim_space().to_lower() } else { expected.trim_space() }
	ok := lhs == rhs
	return GradeCheck{
		grader: 'exact_match'
		passed: ok
		score:  if ok { 1.0 } else { 0.0 }
		reason: if ok { 'matched' } else { 'expected `${rhs}`, got `${lhs}`' }
	}
}

// grade_json_schema validates that actual output decodes as JSON matching schema_def.
pub fn grade_json_schema(actual string, schema_def jsonschema.Definition) GradeCheck {
	decoded := json2.decode[json2.Any](actual, json2.DecoderOptions{}) or {
		return GradeCheck{
			grader: 'json_schema'
			passed: false
			score:  0.0
			reason: 'invalid JSON: ${err.msg()}'
		}
	}
	schema_def.validate_instance(decoded) or {
		return GradeCheck{
			grader: 'json_schema'
			passed: false
			score:  0.0
			reason: err.msg()
		}
	}
	return GradeCheck{
		grader: 'json_schema'
		passed: true
		score:  1.0
		reason: 'valid against JSON Schema'
	}
}

// grade_trajectory evaluates tool-call sequences with optional strict ordering.
pub fn grade_trajectory(actual_tools []string, expected_tools []string, strict_order bool) GradeCheck {
	if expected_tools.len == 0 {
		return GradeCheck{
			grader: 'trajectory'
			passed: true
			score:  1.0
			reason: 'no expected tools configured'
		}
	}
	if strict_order {
		ok := actual_tools == expected_tools
		mut matched := 0
		min_len := if actual_tools.len < expected_tools.len {
			actual_tools.len
		} else {
			expected_tools.len
		}
		for i in 0 .. min_len {
			if actual_tools[i] == expected_tools[i] {
				matched++
			}
		}
		score := f64(matched) / f64(expected_tools.len)
		return GradeCheck{
			grader: 'trajectory'
			passed: ok
			score:  if ok { 1.0 } else { score }
			reason: if ok {
				'exact tool trajectory matched'
			} else {
				'expected ${expected_tools}, got ${actual_tools}'
			}
		}
	}
	mut matched := 0
	for expected in expected_tools {
		if expected in actual_tools {
			matched++
		}
	}
	score := f64(matched) / f64(expected_tools.len)
	ok := matched == expected_tools.len
	return GradeCheck{
		grader: 'trajectory'
		passed: ok
		score:  score
		reason: if ok {
			'all expected tools invoked'
		} else {
			'matched ${matched}/${expected_tools.len} expected tools'
		}
	}
}

// grade_budget verifies latency and token-budget thresholds.
pub fn grade_budget(latency_ms i64, max_latency_ms i64, tokens_used int, max_tokens int) GradeCheck {
	if max_latency_ms > 0 && latency_ms > max_latency_ms {
		return GradeCheck{
			grader: 'budget'
			passed: false
			score:  0.0
			reason: 'latency ${latency_ms}ms exceeded budget ${max_latency_ms}ms'
		}
	}
	if max_tokens > 0 && tokens_used > max_tokens {
		return GradeCheck{
			grader: 'budget'
			passed: false
			score:  0.0
			reason: 'tokens ${tokens_used} exceeded budget ${max_tokens}'
		}
	}
	return GradeCheck{
		grader: 'budget'
		passed: true
		score:  1.0
		reason: 'within latency and token budgets'
	}
}

// evaluate_suite executes all cases against target and produces an aggregate EvalReport.
pub fn evaluate_suite(mut ctx context.Context, cases []EvalCase, target EvalTarget, config EvalConfig) !EvalReport {
	if cases.len == 0 {
		return error('evaluation suite requires at least one EvalCase')
	}
	mut results := []CaseResult{cap: cases.len}
	mut passed_count := 0
	mut total_score := f64(0)
	mut total_latency := i64(0)
	mut total_tokens := 0

	for c in cases {
		ctx_err := ctx.err()
		if ctx_err !is none {
			return ctx_err
		}
		trace := target.run(mut ctx, c.input)!
		mut checks := []GradeCheck{}
		if config.exact_match_required && c.expected_output != '' {
			checks << grade_exact_match(trace.output, c.expected_output, c.case_insensitive)
		}
		if schema_def := c.output_schema {
			checks << grade_json_schema(trace.output, schema_def)
		}
		if c.expected_tools.len > 0 {
			checks << grade_trajectory(trace.tool_calls, c.expected_tools, config.strict_trajectory_order)
		}
		if c.max_latency_ms > 0 || c.max_tokens > 0 {
			checks << grade_budget(trace.latency_ms, c.max_latency_ms, trace.tokens_used,
				c.max_tokens)
		}
		mut case_passed := true
		mut score_sum := f64(0)
		for ch in checks {
			if !ch.passed {
				case_passed = false
			}
			score_sum += ch.score
		}
		case_score := if checks.len > 0 { score_sum / f64(checks.len) } else { 1.0 }
		if case_passed {
			passed_count++
		}
		total_score += case_score
		total_latency += trace.latency_ms
		total_tokens += trace.tokens_used
		results << CaseResult{
			case_id:     c.id
			passed:      case_passed
			score:       case_score
			latency_ms:  trace.latency_ms
			tokens_used: trace.tokens_used
			checks:      checks
		}
	}

	n := cases.len
	return EvalReport{
		suite_name:      config.suite_name
		total:           n
		passed:          passed_count
		failed:          n - passed_count
		pass_rate:       f64(passed_count) / f64(n)
		mean_score:      total_score / f64(n)
		mean_latency_ms: f64(total_latency) / f64(n)
		total_tokens:    total_tokens
		results:         results
	}
}

// export_report_json serializes an EvalReport to JSON.
pub fn export_report_json(report EvalReport) string {
	return json2.encode(report, json2.EncoderOptions{})
}
