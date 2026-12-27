#!/bin/bash
# Usage : ./apply-alerting.sh <seuil_cpu_%> [email_expediteur email_destinataire]
#   - seul le seuil : met a jour la regle d'alerte
#   - avec les emails : configure aussi Alertmanager
set -e
THRESHOLD="${1:?Usage: $0 <seuil_cpu_pourcent> [email_expediteur email_destinataire]}"
SENDER="${2:-}"
RECIPIENT="${3:-}"
DIR="$(cd "$(dirname "$0")" && pwd)"

if ! [[ "$THRESHOLD" =~ ^[0-9]+([.][0-9]+)?$ ]]; then
  echo "Le seuil doit etre un nombre (ex: 80)"; exit 1
fi

echo ">> Regle d'alerte CPU : seuil = ${THRESHOLD} %"
sed "s/__THRESHOLD__/${THRESHOLD}/g" "$DIR/cpu-rules.template.yml" > /tmp/cpu-rules.yml
kubectl create configmap prometheus-rules --from-file=cpu-rules.yml=/tmp/cpu-rules.yml \
  --dry-run=client -o yaml | kubectl apply -f -

if [ -n "$SENDER" ] && [ -n "$RECIPIENT" ]; then
  echo ">> Configuration d'Alertmanager : $SENDER -> $RECIPIENT"
  cat > /tmp/alertmanager.yml <<YAML
global:
  smtp_smarthost: 'smtp.gmail.com:587'
  smtp_from: '${SENDER}'
  smtp_auth_username: '${SENDER}'
  smtp_auth_password_file: '/etc/alertmanager/secret/smtp-password'
  smtp_require_tls: true
route:
  receiver: email
  group_wait: 10s
  group_interval: 1m
  repeat_interval: 1h
receivers:
  - name: email
    email_configs:
      - to: '${RECIPIENT}'
        send_resolved: true
YAML
  kubectl create configmap alertmanager-config --from-file=alertmanager.yml=/tmp/alertmanager.yml \
    --dry-run=client -o yaml | kubectl apply -f -
  rm -f /tmp/alertmanager.yml
fi

kubectl apply -f "$DIR/prometheus.yaml" -f "$DIR/alertmanager.yaml"

# Alertmanager n'est redemarre que si sa configuration (emails) a change.
if [ -n "$SENDER" ] && [ -n "$RECIPIENT" ]; then
  kubectl rollout restart deployment/alertmanager
fi
kubectl rollout status deployment/prometheus --timeout=300s
kubectl rollout status deployment/alertmanager --timeout=300s

# Prometheus n'est PAS redemarre : on attend que la nouvelle regle soit
# visible dans le pod, puis on la recharge a chaud. Ainsi les alertes en cours
# gardent leur etat et l'email RESOLVED peut partir.
echo ">> Attente de la propagation de la regle (jusqu'a 2 min)..."
for i in $(seq 1 24); do
  if kubectl exec deploy/prometheus -- grep -q -E "> ${THRESHOLD}\$" /etc/prometheus/rules/cpu-rules.yml 2>/dev/null; then
    break
  fi
  sleep 5
done
kubectl exec deploy/prometheus -- wget -qO- --post-data='' http://localhost:9090/-/reload
echo ">> Termine. Seuil CPU actif : ${THRESHOLD} % (Prometheus recharge sans redemarrage)"
