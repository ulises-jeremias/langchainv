# Tutorials

Work through these recipes in order. Each section links to the package guide that documents its
current API and limits. The repository's [examples
directory](https://github.com/vlang-science/langchainv/tree/main/examples) contains complete,
compile-checked programs.

## Learning path

1. Start with the runnable [text splitter
    example](https://github.com/vlang-science/langchainv/blob/main/examples/text_splitter/main.v)
    and learn [recursive and Markdown
    chunking](https://github.com/vlang-science/langchainv/blob/main/textsplitter/README.md).
2. Follow the [prompt templates tutorial](tutorials/prompt-templates.md), then parse responses
    with [output
    parsers](https://github.com/vlang-science/langchainv/blob/main/outputparser/README.md).
3. Run the [mock model tutorial](tutorials/offline-model-tests.md) to test model-dependent code
    without a
   provider.
4. Make one [live chat request](tutorials/first-chat.md) with an explicit provider adapter after
    reviewing
   key handling and provider costs.
5. Add [model lifecycle callbacks](tutorials/model-callbacks.md) through a provider-neutral
    middleware wrapper.
6. Review the [embedding
    guides](https://github.com/vlang-science/langchainv/tree/main/embeddings) and [vector store
    adapters](https://github.com/vlang-science/langchainv/tree/main/vectorstores) before
    choosing a retrieval backend.
7. Run the [offline retrieval QA tutorial](tutorials/retrieval-qa.md) before configuring a
    remote vector store.
8. Try [retrieval QA with Azure AI Search](tutorials/azure-ai-search-retrieval.md) after
    reviewing its
   live-service costs and credentials.
9. Compose model operations with
    [chains](https://github.com/vlang-science/langchainv/blob/main/chains/README.md), add
    [memory](https://github.com/vlang-science/langchainv/blob/main/memory/README.md), and expose
    selected [tools](https://github.com/vlang-science/langchainv/tree/main/tools).
10. Try [bounded concurrent document mapping](tutorials/concurrent-document-mapping.md) with an
    offline
    completion model before raising concurrency on a live provider.
11. Run the [offline conversation memory tutorial](tutorials/conversation-memory.md) to see how
    a chain
    carries history between turns.
12. Run the [offline tool-calling tutorial](tutorials/tool-calling-agent.md) before connecting
    live services.
13. Initialize a [conversational ReAct agent with
    memory](tutorials/conversational-agent-memory.md) and
    inspect how `chains.call` moves prior turns through the executor.
14. Review the [production guide](production.md), [security
    policy](https://github.com/vlang-science/langchainv/blob/main/SECURITY.md), [contribution
    and validation](https://github.com/vlang-science/langchainv/blob/main/CONTRIBUTING.md), and
    [parity ledger](reference.md) before deployment.
15. [Return stored vectors](tutorials/returning-vectors.md) when you need the original
    embeddings for
    inspection or downstream calculations.
16. Persist bounded remote conversation history with the
    [Zep chat history tutorial](tutorials/zep-chat-history.md); the example reads by default and
    requires a
    second opt-in before writing.
17. Connect an existing Dolt database with [Dolt vector search](tutorials/dolt-vector-search.md)
    after
    reviewing the explicit index-build cost and approximate-recall behavior.
18. Query a [SQL database](tutorials/sql-database.md) with SQLite fixtures and parameterized
    values before
    connecting an agent or application to a persistent database.
19. Set up a Redis Stack HASH vector index with the
    [Redis vector search guide](tutorials/redis-vector-search.md) before binding the adapter to it.
20. Provision a cosine k-NN mapping with the
    [OpenSearch vector search guide](tutorials/opensearch-vector-search.md) before indexing
    documents.
21. Provision a MariaDB vector table and separately schedule its cosine index build with the
    [MariaDB vector search guide](tutorials/mariadb-vector-search.md).
22. Set up a dimensioned PostgreSQL vector table and schedule its cosine HNSW index with the
    [pgvector tutorial](tutorials/pgvector-vector-search.md).

## Recipes by task

| Task | Start here | Notes |
|---|---|---|
| Make a first chat request | [First chat tutorial](tutorials/first-chat.md) | Sends a billable live request; keep the API key in the environment. |
| Configure Anthropic thinking | [Anthropic thinking tutorial](tutorials/anthropic-thinking.md) | Sends one live request; supported models, effort levels, and thinking modes vary. |
| Test model-dependent code offline | [Mock model tutorial](tutorials/offline-model-tests.md) | No API key or network calls; adapter HTTP behavior should use an injected fake transport. |
| Build retrieval QA | [Retrieval tutorial](tutorials/retrieval-qa.md) | Uses in-memory storage and deliberately simple fakes; no semantic embeddings or external services. |
| Inspect search embeddings | [Return stored vectors](tutorials/returning-vectors.md) | Shows opt-in result vectors with an offline in-memory store; remote adapters have backend-specific limits. |
| Run retrieval QA against Azure AI Search | [Azure retrieval tutorial](tutorials/azure-ai-search-retrieval.md) | Explicit live opt-in; sends text to OpenAI and Azure and can incur usage charges. |
| Map documents concurrently | [Concurrent mapping tutorial](tutorials/concurrent-document-mapping.md) | Uses a stateless offline model; the chain defaults to one worker and accepts at most five. |
| Carry conversation history | [Conversation memory](tutorials/conversation-memory.md) | Uses an in-memory buffer and a deterministic completion fake; history is process-local. |
| Persist chat history remotely | [Zep chat history](tutorials/zep-chat-history.md) | Reads one Zep API v2 session by default; appending requires another explicit opt-in. |
| Retrieve from Dolt | [Dolt vector search](tutorials/dolt-vector-search.md) | Requires an injected MySQL-compatible engine; table initialization and alpha vector-index creation are explicit operations. |
| Retrieve from Redis Stack | [Redis vector search](tutorials/redis-vector-search.md) | Explicit FLAT/COSINE index creation scans matching HASH records and consumes Redis server memory. |
| Retrieve from OpenSearch | [OpenSearch vector search](tutorials/opensearch-vector-search.md) | Explicit cosine k-NN index creation; choose a matching embedding dimension before provisioning. |
| Retrieve from MariaDB | [MariaDB vector search](tutorials/mariadb-vector-search.md) | Explicit table setup and separately invoked approximate index build; index work uses database resources. |
| Retrieve from PostgreSQL with pgvector | [pgvector search](tutorials/pgvector-vector-search.md) | Install the extension first; HNSW creation is an explicit database resource operation. |
| Persist conversation history | [Memory backend guide](https://github.com/vlang-science/langchainv/blob/main/memory/README.md) | SQLite and bounded PostgreSQL history are session-isolated; PostgreSQL requires an application-provided engine. |
| Dispatch model tool calls | [Tool-calling agent](tutorials/tool-calling-agent.md) | Uses the bounded calculator and a staged fake model; no provider requests. |
| Keep history in a tool-using conversation | [Conversational ReAct agent](tutorials/conversational-agent-memory.md) | Uses executor memory and an offline model; swap in a provider only after reviewing its limits. |
| Split plain text or Markdown | [textsplitter](https://github.com/vlang-science/langchainv/blob/main/textsplitter/README.md) | Token chunking uses an injected tokenizer; no tokenizer data downloads. |
| Generate chat completions | [OpenAI](https://github.com/vlang-science/langchainv/blob/main/llms/openai/README.md), [Ollama](https://github.com/vlang-science/langchainv/blob/main/llms/ollama/README.md), or another provider README | Provider options and streaming support differ. |
| Embed documents | [embeddings](https://github.com/vlang-science/langchainv/tree/main/embeddings) | Select a provider and inspect its batch and input limits. |
| Retrieve from a vector database | [vectorstores](https://github.com/vlang-science/langchainv/tree/main/vectorstores) | Several adapters require an existing index or collection. |
| Use Cloud SQL for PostgreSQL or AlloyDB for vectors | [pgvector adapter guide](https://github.com/vlang-science/langchainv/blob/main/vectorstores/pgvector/README.md#cloud-sql-and-alloydb) | Supply a compatible PostgreSQL engine and provision the vector schema; Cloud-specific connection, auth, and embedding features are outside the adapter. |
| Load files | [documentloaders](https://github.com/vlang-science/langchainv/blob/main/documentloaders/README.md) | Limits and external runtime requirements are documented per loader. |
| Add SQL tools | [SQL database tools](https://github.com/vlang-science/langchainv/blob/main/tools/sqldatabase/README.md) | Use parameterized queries and least-privilege credentials. |
| Prepare a service for deployment | [Production guide](production.md) | Review data handling, resource bounds, cancellation, retries, and tool access. |
| Query SQL with bound values | [SQL database tutorial](tutorials/sql-database.md) | The example uses in-memory SQLite; hidden tables are not access control. |

The tutorials favor offline, runnable examples where practical. A package
marked partial in the parity ledger may have important unsupported behavior;
use its README as the precise contract. Review the [production guide](production.md)
before exposing tools or provider-backed workflows to users.
