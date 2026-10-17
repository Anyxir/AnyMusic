/// Colonne vertébrale d'erreurs typées de l'application.
///
/// Les frontières (repositories, services) retournent un [Result] au lieu de
/// lever une exception : les échecs récupérables sont des valeurs.
library;

/// Succès ou échec de type [F] portant une valeur de type [T].
///
/// Sous-classez via [Ok] (valeur) ou [Err] (échec) ; la classe est `sealed`
/// pour forcer un `switch` exhaustif côté appelant.
sealed class Result<T, F> {
  const Result();
}

/// Un [Result] réussi transportant la valeur [value].
final class Ok<T, F> extends Result<T, F> {
  const Ok(this.value);

  /// La valeur de succès.
  final T value;
}

/// Un [Result] en échec transportant l'échec [failure].
final class Err<T, F> extends Result<T, F> {
  const Err(this.failure);

  /// L'échec typé.
  final F failure;
}

/// Destructuration exhaustive d'un [Result] en une seule expression.
extension ResultX<T, F> on Result<T, F> {
  /// Appelle [ok] si le résultat est un [Ok], [err] sinon.
  R when<R>({required R Function(T) ok, required R Function(F) err}) =>
      switch (this) {
        Ok<T, F>(:final value) => ok(value),
        Err<T, F>(:final failure) => err(failure),
      };
}
