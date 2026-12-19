# Validation des formulaires en cours de saisie

## Contrat

BWF vérifie à la compilation que le POST accepte un corps avec des champs et que ses réponses 200 et 422 déclarent les mêmes formats de validation, sans en-têtes de réponse personnalisés. Le corps peut être URL-encodé ou JSON. Si les deux sont proposés, ils partagent le schéma.

- Pour le HTML, une vue typée relie le POST à son rendu. Par exemple, le GET de l’éditeur reçoit un paramètre `Gen.CreateArticleView<Draft.BusinessError>` pour `POST /articles`. Une fonction de rendu HTML typée dans le module POST convient aussi. Sans cette vue, un contrôleur HTML existant garde le traitement ordinaire, même avec 200 et 422.
- Pour une réponse de validation exclusivement JSON, BWF reconnaît le schéma de résultat sans exiger de vue HTML.
- Lors de la création d’un contrôleur manquant, `bwf sync` propose un rendu HTML si le contrat le permet et si aucune page ne présente encore le formulaire.

Pour un formulaire URL-encodé ordinaire, `input: Gen.Registration` reçoit les données valides. BWF renvoie 422 si le décodage échoue. Pour traiter vous-même les erreurs, déclarez `input: Form.Submission<Gen.Registration>` et traitez `Form.Accepted` et `Form.Rejected`. Une requête `BWF-Validate` sur une opération ordinaire est refusée avant l’appel à l’action.

`Content-Type` décrit les données envoyées. `Accept` choisit le rendu parmi les formats déclarés. Journal offre `text/html` et `application/json`. Dans une opération avec session, un client JSON transmet aussi le cookie et `X-CSRF-Token`.

Réserver l’en-tête de requête `BWF-Validate` à BWF. Conserver un seul schéma complet pour l’action, avec ses propriétés obligatoires. BWF interprète cet en-tête pour limiter la validation aux champs sélectionnés. Un validateur OpenAPI générique qui applique le schéma complet aux requêtes intermédiaires refusera les champs manquants.

| BWF-Validate | Champs vérifiés | Réponse |
|---|---|---|
| `username` | Nom seul | HTML ou JSON 200, même en cas d’erreur de champ |
| `username,email` | Nom et adresse | HTML ou JSON 200 |
| `*` | Tous | HTML ou JSON 200, sans action |
| Absent | Tous | Action si tout est valide, sinon HTML ou JSON 422 |
| Vide, répété, inconnu ou mélange de `*` et de noms | Aucun | 400, sans action |

Une valeur absente dans la sélection déclenche la contrainte de présence si elle est obligatoire. Hors sélection, le champ reste non vérifié. Une chaîne vide est présente, sauf pour le mot de passe facultatif d’un formulaire URL-encodé. Un scalaire répété est invalide. Les tableaux conservent l’ordre. Les valeurs d’un champ secret restent disponibles pour le traitement métier et sont exclues des données générées pour la vue.

### Connexion et réglages du compte

Les trois formulaires de compte partagent les réponses OpenAPI `ValidationPreview` et `ValidationErrors`. La [connexion](../examples/canonical/routes/login/get.bend) reçoit `Gen.LoginView<Login.BusinessError>`. Quand l’adresse change, HTMX envoie uniquement `email` avec `BWF-Validate: email`. Le serveur vérifie le format de l’adresse. Seule une soumission complète déclenche la recherche du compte et la vérification du mot de passe.

La [soumission](../examples/canonical/routes/login/post.bend) renvoie la même erreur pour un compte inconnu et un mot de passe erroné. Le type de retour `IO(Gen.LoginResult(Login.BusinessError))` suffit pour déclarer cette erreur métier. BWF applique la validation OpenAPI par défaut, sans fonction `validate` supplémentaire.

```bend
def invalid_credentials() -> Gen.LoginResult(Login.BusinessError):
  Fail{Form.Business{Gen.CredentialsFieldPassword{}, Login.InvalidCredentials{}}}
```

La vue associe ce refus à `GenMessages.InvalidCredentials{}` et place le message traduit sous le mot de passe. Le serveur renvoie le formulaire à HTMX, la page complète au navigateur ou le code `invalid_credentials` sur le champ `password` en JSON. Les trois réponses ont le statut 422. Le serveur conserve l’adresse saisie et ne renvoie jamais le mot de passe.

Les [réglages](../examples/canonical/routes/settings/post.bend) ajoutent une fonction `validate` qui normalise le nom et l’adresse et vérifie le protocole de l’image. Une URL FTP renvoie le code `image_invalid` pour le champ `image`. La [vue](../examples/canonical/routes/settings/get.bend) reprend les valeurs saisies et affiche les erreurs ensemble. Une prévalidation ne modifie jamais le profil. Le nom et l’adresse normalisés sont comparés aux autres comptes. Un utilisateur peut conserver ses propres valeurs.

Si un autre compte utilise le nom ou l’adresse, la prévalidation renvoie 200 avec l’erreur du champ. La soumission renvoie 422 avec le même code, `username_taken` ou `email_taken`. Les deux erreurs peuvent apparaître ensemble. Si un autre compte réserve une valeur entre la vérification et l’écriture, les contraintes d’unicité de PostgreSQL protègent la ligne. L’action vérifie alors quel champ est en conflit. Sans conflit confirmé, une écriture en échec renvoie 500.

L’inscription et les réglages partagent les schémas `AccountUsername`, `Email` et `NewPassword`. Seule l’inscription exige le mot de passe. Sur `POST /settings`, le décodeur fournit un `Maybe<&2, Gen.NewPassword>` à l’action. Un champ absent ou une seule valeur vide donne `None{}` et conserve le mot de passe. Une valeur non vide doit satisfaire les bornes du schéma avant de produire `Some{secret}`. Le décodeur rejette les doublons avant l’écriture.

Cette convention concerne les champs scalaires facultatifs de format `password` envoyés en `application/x-www-form-urlencoded`. En JSON, une chaîne vide reste une valeur soumise aux contraintes du schéma. Le contrôleur vérifie les valeurs transformées après normalisation et réserve les URL d’image aux protocoles HTTP et HTTPS.

## Ordre des appels

1. Appliquer la session, les droits et la protection CSRF de l’opération.
2. Identifier la sélection. Construire indépendamment chaque valeur sélectionnée avec le décodeur du contrat. Conserver les erreurs de chaque champ.
3. Exécuter une fois la validation métier sur les champs typés. Une règle de groupe attend que ses arguments soient tous valides. Une erreur sur un autre champ ne doit pas la masquer. Quand le module ne déclare pas `validate`, BWF ne vérifie que le contrat OpenAPI. Les règles ne doivent jamais effectuer l’écriture finale.
4. Pour une vérification, appeler uniquement le rendu du résultat. Pour une soumission, reconstruire le résultat complet et rappeler toutes les règles même après une vérification réussie. Seule une soumission sans erreur atteint `action`. La base continue de garantir l’unicité lors de l’insertion.

## Ce que BWF génère

Dans les exemples, `import ../../Gen/Types.bend as Gen` donne accès au module généré. `Form` fournit les fonctions partagées. `Account` désigne le modèle métier de Journal.

Dans [le contrat de Journal](../examples/canonical/openapi.yaml), `NewPassword` porte `minLength: 8`, `maxLength: 256`, `format: password` et `writeOnly: true`. À partir de ces propriétés, le compilateur produit les éléments suivants.

- `Gen.refine_NewPassword(s)` renvoie une valeur vérifiée ou une erreur typée `NewPasswordTooShort{8n}` ou `NewPasswordTooLong{256n}`. Les prédicats qui produisent la preuve déterminent aussi le motif du rejet. `Gen.make_NewPassword` conserve sa signature à erreur texte pour les appels existants. En cas de succès, `Gen.NewPassword` associe la chaîne à une preuve `Url.Proof(valid_NewPassword(value))`. La preuve concerne la chaîne d’origine. Pour vérifier une chaîne transformée, repasser par le constructeur.
- `Gen.RegisterInput` donne un `Form.Checked` par champ. Pour le mot de passe, les trois cas possibles sont `Unchecked{}`, `Invalid{reason}` et `Valid{password}` avec `password: Gen.NewPassword`.
- `Gen.RegisterValues` conserve les listes brutes du nom et de l’adresse. Une liste distingue une absence, une chaîne vide, des doublons et les éléments successifs d’un tableau. Une propriété marquée `writeOnly: true` ou `format: password` est absente des valeurs brutes. Seul son état figure dans la vue. Une erreur de contrainte contient un motif et éventuellement une limite, sans la valeur rejetée.
- `Gen.RegistrationField` identifie le champ d’une erreur. Dans la vue, `Form.Broken{problème}` indique un rejet au décodage et `Form.Denied{erreur}` un refus métier. `Account.BusinessError(champ)` donne les refus possibles pour chaque champ. Pour le mot de passe, ce type vaut `Empty`.
- `Gen.assemble_Register` construit `Gen.Registration` à partir des champs déjà vérifiés si tous sont valides. Une vérification partielle ne peut pas déclencher l’action, même si toutes les données sont présentes.

BSX déduit `required` pour une chaîne obligatoire de longueur minimale positive. Pour les entrées texte, il rend les bornes en points de code avec `pattern` et laisse assez d’unités UTF-16 dans `maxlength` pour les caractères supplémentaires. Journal garde `type="email"` pour le navigateur. BWF valide automatiquement les champs `format: email`. Pour les formulaires de Journal, la valeur typée est vérifiée après suppression des espaces en début et en fin de saisie. En cas d’erreur, la vue peut réafficher le texte original.

## Ce que l’application écrit

La [route POST de Journal](../examples/canonical/routes/register/post.bend) expose les fonctions suivantes.

```bend
def validate(context: Controller.Context, input: Gen.RegisterInput) -> IO(Gen.RegisterValidation(Account.BusinessError)):
  Gen.fields_Register(~Account.BusinessError,input,Account.username,Account.email,Form.keep(~Gen.NewPassword,~Empty))

def action(context: Controller.Context, account: Gen.Registration) -> IO(Gen.RegisterResult(Account.BusinessError)):
  Gen.Registration{name,email,password} = account
  do IO<Gen.RegisterResult(Account.BusinessError)>:
    hash : Result<&1,&1,U32 & String,String> <- Auth.hash(Gen.encode_NewPassword(password))
    store_account(hash, context, name, email)
```

- `validate` est facultative. `Gen.fields_Register` appelle une règle par champ sélectionné et valide, dans l’ordre du schéma. Les règles indépendantes s’exécutent même si une autre échoue. Pour une règle de groupe, `Form.transform2` attend deux entrées valides et reçoit le champ auquel associer une erreur.
- `Account.username` et `Account.email` reconstruisent des valeurs vérifiées après normalisation. `Form.keep` conserve le mot de passe déjà vérifié. Le résultat complet reste un `Gen.Registration`.
- `action` reçoit `Gen.Registration` uniquement après une soumission valide. Elle peut renvoyer directement `IO(Gen.RegisterResponse)`. La signature `IO(Gen.RegisterResult(Account.BusinessError))` accepte aussi `Fail{Form.Business{field,error}}` pour signaler un conflit d’unicité à l’insertion. Le même rendu affiche alors le rejet 422.

## Langue et messages

Journal transforme `Accept-Language` à l’entrée de la requête avec `I18n.for_request`. `GenRoutes.endpoints(locale)` transmet une valeur de type `GenMessages.Locale`. Le catalogue de référence détermine les constructeurs de `GenMessages.Message` et leurs paramètres. Une clé absente dans une traduction, un mauvais type de paramètre ou un cas oublié font échouer la compilation.

```bend
def username_message(error: Form.Reason<Gen.AccountUsernameError, Account.UsernameError>) -> GenMessages.Message:
  match error:
    case Form.Broken{problem}: Fields.username(problem)
    case Form.Denied{Account.InvalidName{}}: GenMessages.UsernameInvalid{}
    case Form.Denied{Account.Taken{}}: GenMessages.UsernameTaken{}
    case Form.Denied{Account.CannotCheck{}}: GenMessages.CheckFailed{}
```

Les vues partagent les traductions des contraintes de champ dans [AccountFields.bend](../examples/canonical/components/AccountFields.bend), importé sous le nom `Fields`. La fonction `message` de la [vue d’inscription](../examples/canonical/routes/register/get.bend) associe chaque `Gen.RegisterIssue<Account.BusinessError>` à un message. Une opération exclusivement JSON peut déclarer cette fonction dans le POST. Une demande avec `BWF-Validate: username`, `Accept: application/json` et `Accept-Language: fr` peut recevoir en 200 le résultat suivant.

```json
{"valid":false,"errors":[{"field":"username","code":"username_taken","message":"Ce nom est déjà utilisé"}]}
```

Le code est la clé du catalogue et reste identique dans toutes les langues. Une soumission invalide reçoit la même structure en 422. Une création réussie dans Journal ouvre la session et renvoie la redirection 303 déclarée dans le contrat.

## Choix de la vue HTML

Dans `routes/register/get.bend`, ajoutez l’état du formulaire aux paramètres de l’action. BWF le construit à partir de l’opération `register` et du type des erreurs métier du POST.

```bend
def action(locale: GenMessages.Locale, context: Controller.Context, form: Gen.RegisterView<Account.BusinessError>) -> IO(Gen.RegisterPageResponse):
  do IO<Gen.RegisterPageResponse>:
    return Gen.RegisterPage200{registration_form(locale, form)}
```

À l’ouverture, les champs sont `Unseen`. Une demande de validation HTML ou un refus HTML rappelle cette action avec les valeurs réaffichables et les états `Unseen`, `Passed` ou `Failed{raison}`. Une valeur explicite du contrôle a priorité sur la valeur brute. Écrivez le HTML du message dans la vue. Une page peut prendre plusieurs paramètres de formulaire de types distincts. Seul le formulaire envoyé reçoit ses valeurs et ses erreurs.

BWF choisit parmi les GET dont l’action accepte ce type. Il utilise l’URL locale de `HX-Current-URL` pour HTMX ou le `Referer` local, puis la seule page compatible ou le GET du même chemin. Une ambiguïté restante produit une erreur 400. La page doit rendre un formulaire dont l’attribut `action` cible le POST soumis.

Une validation en cours de saisie renvoie le formulaire en 200. Après refus, le navigateur reçoit la page en 422 et HTMX reçoit le formulaire en 422. Si le GET renvoie une erreur ou une redirection, cette réponse est conservée. Le JSON et les soumissions acceptées évitent le rappel du GET.

```bend
def username_feedback(locale: GenMessages.Locale, status: Form.Status<Gen.AccountUsernameError, Account.UsernameError>) -> Html.Html:
  match status:
    case Form.Unseen{}: <></>
    case Form.Passed{}: <span class="text-sm text-muted-foreground">{GenMessages.username_available(locale)}</span>
    case Form.Failed{reason}:
      <ui-field-error id="error-username" data-slot="field-error" data-bwf-error-for="username" match="true" role="alert">
        <strong>{GenMessages.translate(locale, username_message(reason))}</strong>
      </ui-field-error>
```

Le serveur renvoie le formulaire à chaque vérification. HTMX extrait les messages et laisse les contrôles en place. Conservez les cibles dans le DOM pour effacer une ancienne erreur.

Pour vérifier deux champs ensemble, regroupez leurs messages dans une zone commune. Dans cette variante, chaque identifiant apparaît une fois dans le formulaire.

```html
<button type="button" hx-post={url("/register")}
        hx-headers='{"BWF-Validate":"username,email"}'
        hx-select="#username-feedback, #email-feedback"
        hx-target="#identity-feedback" hx-sync="this:replace">
  Vérifier mes coordonnées
</button>
<div id="identity-feedback" aria-live="polite">
  <div id="username-feedback">{username_message}</div>
  <div id="email-feedback">{email_message}</div>
</div>
```

BSX ajoute `hx-params="username,email"`. La protection CSRF utilise l’en-tête habituel de BWF. Le serveur refuse les champs extérieurs à la sélection, sauf `_csrf`. Utiliser `*` envoie aussi les secrets. Sans HTMX, le formulaire HTML reste utilisable pour la soumission finale. Un proxy qui retire `BWF-Validate` peut transformer une vérification complète en soumission, comme le précise [l’ADR 0018](adr/0018-validation-des-formulaires.md).

## Vue et vérification

La vue choisit le déclencheur et la cible HTMX. BSX vérifie la destination et les noms fournis dans l’en-tête et déduit la liste des données à transmettre. Les erreurs sont traduites au rendu. Une réponse arrivée après une nouvelle saisie ne doit pas remplacer l’état récent du champ ou de son groupe. Une correction doit pouvoir effacer l’erreur précédente. Un rejet final conserve les modifications locales et ne renvoie jamais le mot de passe dans le HTML.

Vérifier sur Journal les requêtes directes avec et sans en-tête, le refus CSRF, la validation partielle suivie d’une soumission, les erreurs simultanées, l’absence d’écriture lors de `*`, les pages et fragments 422 et la redirection de succès. Vérifier aussi qu’un POST ordinaire garde sa signature et ne déclenche aucune écriture si le client demande une prévalidation.
