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
kubectl rollout restart deployment/prometheus deployment/alertmanager
kubectl rollout status deployment/prometheus --timeout=300s
kubectl rollout status deployment/alertmanager --timeout=300s
echo ">> Termine. Seuil CPU actif : ${THRESHOLD} %"
