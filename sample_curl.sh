curl -k -X POST \
  -H "Authorization: Bearer $TOKEN" \
  -H "Content-Type: application/json" \
  https://advanced-raw-testing.apps-crc.testing/v2/models/advanced-raw/infer \
  -d @/home/allausas/Downloads/request_dog.json 
