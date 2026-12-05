# Exposer les opérations OpenAPI en MCP

BWF générera un outil MCP pour chaque opération marquée `x-bwf-mcp: true` dans le contrat OpenAPI. L’adaptateur MCP appliquera la politique d’accès de l’opération, puis appellera la même action typée que l’adaptateur HTTP. L’application pourra ainsi publier une sélection d’opérations sans déclarer une deuxième interface ni dupliquer les contrôleurs.

La première version intégrera un point d’entrée `/mcp` en Streamable HTTP et prendra en charge les opérations de lecture et d’écriture qui déclarent une réponse de succès JSON. Si une opération propose aussi du HTML, l’adaptateur MCP sélectionnera le JSON. `bwf check` signalera les opérations annotées que le générateur ne sait pas adapter.

La projection reprend la convention du convertisseur OpenAPI d’UTCP. L’`operationId` nomme l’outil, les paramètres sont au premier niveau et le corps se place sous `body`. L’invocation passe par l’adaptateur HTTP généré dans le même processus afin de conserver le décodage, les sessions et les contrôles CSRF de BWF. [Convertisseur OpenAPI d’UTCP](https://github.com/universal-tool-calling-protocol/typescript-utcp/blob/main/packages/http/src/openapi_converter.ts)
