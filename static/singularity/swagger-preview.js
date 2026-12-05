const swaggerRoot = document.getElementById('swagger-ui')
const spec = JSON.parse(swaggerRoot.dataset.openapi)
const embedded = window.self !== window.top
document.documentElement.classList.toggle('embedded', embedded)

window.SwaggerUIBundle({
  domNode: swaggerRoot,
  spec: embedded ? { ...spec, paths: { '/articles': { post: spec.paths['/articles'].post } } } : spec,
  deepLinking: !embedded,
  docExpansion: embedded ? 'full' : 'list',
  defaultModelsExpandDepth: embedded ? -1 : 1,
  defaultModelRendering: 'model',
  defaultModelExpandDepth: 4,
  supportedSubmitMethods: [],
  validatorUrl: null,
})
