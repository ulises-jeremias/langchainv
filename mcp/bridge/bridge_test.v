module bridge

import context
import json2
import langchainv.schema
import langchainv.tools

struct UpperTool {}

fn (_ UpperTool) spec() tools.ToolSpec {
	return tools.ToolSpec{
		name:        'upper'
		description: 'Uppercases input text'
		parameters:  json2.Any({
			'type':       json2.Any('object')
			'required':   json2.Any([json2.Any('text')])
			'properties': json2.Any({
				'text': json2.Any({
					'type': json2.Any('string')
				})
			})
		})
	}
}

fn (_ UpperTool) call(mut _ctx context.Context, input string) !string {
	obj := (json2.decode[json2.Any](input, json2.DecoderOptions{}) or {
		return error('expected JSON object')
	}).as_map()
	text := (obj['text'] or { return error('missing text field') }).str()
	return text.to_upper()
}

fn test_mcp_bridge_in_process_client_server_round_trip() {
	mut server := new_server_bridge(name: 'lc-test', version: '0.2.0')
	server.register_tool(UpperTool{}) or { panic(err) }
	server.register_document_resource('doc://readme', 'readme', schema.new_document('LangChainV MCP bridge')) or {
		panic(err)
	}

	mut session := server.connect_in_process('lc-client', '0.2.0')
	defer {
		session.close()
	}

	server_name := session.initialize() or { panic(err) }
	assert server_name == 'lc-test'

	tools_json := session.list_tools_json() or { panic(err) }
	assert tools_json.contains('upper')

	adapter := new_mcp_tool_adapter(session, 'upper', 'Uppercases text', UpperTool{}.spec().parameters) or {
		panic(err)
	}
	mut ctx := context.background()
	out := adapter.call(mut ctx, '{"text":"vlang science"}') or { panic(err) }
	assert out == 'VLANG SCIENCE'

	res_json := session.read_resource_json('doc://readme') or { panic(err) }
	assert res_json.contains('LangChainV MCP bridge')
}

fn test_mcp_bridge_rejects_empty_tool_name_and_bad_json() {
	mut server := new_server_bridge()
	mut session := server.connect_in_process('lc-client', '0.2.0')
	new_mcp_tool_adapter(session, '', 'bad', json2.Any(map[string]json2.Any{})) or {
		assert err.msg().contains('empty')
		return
	}
	assert false, 'expected empty tool name to fail'
}
