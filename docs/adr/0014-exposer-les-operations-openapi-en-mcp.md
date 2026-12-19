# Exposer les opérations OpenAPI en MCP

BWF génère un constructeur `Gen.McpTool` pour chaque opération compatible dont le succès final propose du JSON. L’application sélectionne explicitement les outils à publier dans `tools()` du fichier `mcp.bend`. Une nouvelle opération HTTP reste donc privée pour MCP tant que l’application ne l’ajoute pas à cette liste.

Le routeur généré monte `POST /mcp` en Streamable HTTP si le fichier existe. La découverte et l’appel utilisent la même sélection. Si un constructeur sélectionné disparaît, la compilation échoue. Les routeurs manuels passent leur liste à `Gen.mount_mcp(~handler, tools)`.

La projection reprend la convention du convertisseur OpenAPI d’UTCP. L’`operationId` nomme l’outil, les paramètres sont au premier niveau et le corps se place sous `body`. L’invocation passe par l’adaptateur HTTP généré dans le même processus afin de conserver le décodage, les sessions et les contrôles CSRF de BWF. [Convertisseur OpenAPI d’UTCP](https://github.com/universal-tool-calling-protocol/typescript-utcp/blob/main/packages/http/src/openapi_converter.ts)
