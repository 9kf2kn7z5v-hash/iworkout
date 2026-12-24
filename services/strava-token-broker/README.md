# Connexion Strava

Enregistrer iWorkout dans les paramètres API de Strava avec le domaine de rappel `localhost`. Le rappel de l’application est `iworkout-strava://localhost`.

Déployer `worker.js` sur un service compatible Cloudflare Workers. Configurer `STRAVA_CLIENT_ID` et le secret `STRAVA_CLIENT_SECRET` côté serveur. Activer une limitation de débit et ne pas journaliser les corps des requêtes. Le worker échange les codes et renouvelle les jetons auprès de Strava.

Lors de la compilation iOS, définir les réglages Xcode `STRAVA_CLIENT_ID` et `STRAVA_TOKEN_BROKER_URL`, ce dernier étant l’URL HTTPS du worker. Le secret reste sur le serveur. Les installations ayant déjà des identifiants Strava dans le trousseau conservent leur connexion historique.
