# Automation rule import

URLCheck can import one automation rule from an external application or a link. The
import always asks for confirmation and replaces a rule with the same name.

Use the following URI, with the JSON value URL-encoded:

```
urlcheck://automation/import?rule=%7B%22Rule%20name%22%3A%7B%22regex%22%3A%22%5Ehttps%3A%2F%2Fexample%5C%5C.com%2F.%2A%24%22%2C%22action%22%3A%22open%22%2C%22enabled%22%3Atrue%7D%7D
```

The `rule` query parameter must be a JSON object containing exactly one rule. Its
format is the same as one entry in the [automations configuration](https://github.com/TrianguloY/URLCheck/wiki/Automations).
For example, a link can be generated in Android with `Uri.Builder` and
`appendQueryParameter("rule", ruleJson)`, which takes care of URL encoding.

The URI is intended for explicit user actions. It is not a silent configuration
endpoint: URLCheck displays the rule name and requires the user to confirm the
import.
