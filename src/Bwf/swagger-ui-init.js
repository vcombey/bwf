{
  const swaggerRoot = document.getElementById('swagger-ui');

  window.SwaggerUIBundle({
    domNode: swaggerRoot,
    spec: JSON.parse(swaggerRoot.dataset.openapi),
    supportedSubmitMethods: swaggerRoot.dataset.submitMethods.toLowerCase().split(/\s+/).filter(Boolean),
    validatorUrl: null,
  });
}
