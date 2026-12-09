#!/usr/bin/env bash
set -euo pipefail

echo "======================================================"
echo " WARIS-GCP v4.1 — One-Click Google Cloud Installer"
echo "======================================================"

PROJECT_ID="$(gcloud config get-value project 2>/dev/null || true)"
if [ -z "$PROJECT_ID" ]; then
  echo "[!] กรุณาเลือกโปรเจกต์ก่อนด้วยคำสั่ง: gcloud config set project YOUR_PROJECT_ID"
  exit 1
fi

REGION="${WARIS_REGION:-asia-southeast1}"
MEDIA_REGION="${WARIS_MEDIA_REGION:-us-central1}"
SERVICE_NAME="${WARIS_SERVICE_NAME:-atlas-browser-agent}"
MEDIA_BUCKET="${PROJECT_ID}-waris-media-vault"

echo "[1/6] เปิดใช้งาน Google Cloud APIs ครบวงจร (Cloud Run, Vertex AI, Firestore, Secret Manager, Storage, Scheduler)..."
gcloud services enable   run.googleapis.com   cloudbuild.googleapis.com   secretmanager.googleapis.com   firestore.googleapis.com   storage.googleapis.com   cloudscheduler.googleapis.com   eventarc.googleapis.com   integrations.googleapis.com   aiplatform.googleapis.com   gmail.googleapis.com   drive.googleapis.com   sheets.googleapis.com   docs.googleapis.com   calendar-json.googleapis.com

echo "[2/6] ตั้งค่าฐานข้อมูลความจำ 4D (Firestore Native) และเปิดระบบล้างขยะอัตโนมัติ (TTL)..."
gcloud firestore databases create --location="$REGION" --type=firestore-native 2>/dev/null || echo " -> Firestore พร้อมใช้งานอยู่แล้ว"
gcloud firestore fields ttls update expires_at   --collection-group=waris_a06_mutations --enable-ttl --async 2>/dev/null || true
gcloud firestore fields ttls update expires_at   --collection-group=waris_ephemeral_workspaces --enable-ttl --async 2>/dev/null || true

echo "[3/6] สร้างคลังเก็บภาพและวิดีโอต่อเนื่อง (Cloud Storage Media Continuity Vault)..."
gcloud storage buckets create "gs://${MEDIA_BUCKET}" --location="$REGION" --uniform-bucket-level-access 2>/dev/null || echo " -> Media Bucket พร้อมใช้งานอยู่แล้ว"

echo "[4/6] ตรวจสอบตู้เซฟ Secret Manager สำหรับ GEMINI_API_KEY..."
if ! gcloud secrets describe GEMINI_API_KEY >/dev/null 2>&1; then
  if [ -n "${GEMINI_API_KEY:-}" ]; then
    printf "%s" "$GEMINI_API_KEY" | gcloud secrets create GEMINI_API_KEY --data-file=-
    echo " -> บันทึก GEMINI_API_KEY เข้า Secret Manager เรียบร้อย"
  else
    echo " -> [หมายเหตุ] ยังไม่มี GEMINI_API_KEY ใน Secret Manager (ระบบจะใช้สิทธิ์ Vertex AI ADC ของ Cloud Run แทนอัตโนมัติ)"
  fi
fi

echo "[5/6] รันชุดจำลองและตรวจสอบความแม่นยำก่อนติดตั้งจริง (Pre-Flight Simulation Check)..."
python3 src/waris/sim_benchmark.py --quick-verify

echo "[6/6] อัปเดตและ Deploy บริการ WARIS-GCP v4.1 ขึ้น Cloud Run (${SERVICE_NAME})..."
gcloud run deploy "$SERVICE_NAME"   --source .   --region "$REGION"   --memory 2Gi   --cpu 2   --max-instances 2   --set-env-vars "GCP_PROJECT_ID=${PROJECT_ID},GCP_REGION=${REGION},VERTEX_MEDIA_REGION=${MEDIA_REGION},MEDIA_BUCKET=${MEDIA_BUCKET},WARIS_THEME=smart-office"   --allow-unauthenticated

SERVICE_URL="$(gcloud run services describe "$SERVICE_NAME" --region "$REGION" --format='value(status.url)')"
echo "======================================================"
echo " ติดตั้งสำเร็จ! ระบบพร้อมใช้งานที่: ${SERVICE_URL}"
echo " ตรวจใบประกาศ A2A Agent Card: ${SERVICE_URL}/.well-known/agent.json"
echo " ตรวจสุขภาพระบบ: ${SERVICE_URL}/health"
echo "======================================================"
