const request = require('supertest');
const app = require('../src/app');

describe('GET /health', () => {
  it('responde 200 con status ok', async () => {
    const res = await request(app).get('/health');
    expect(res.status).toBe(200);
    expect(res.body).toEqual({ status: 'ok' });
  });
});

describe('GET /api/products', () => {
  it('devuelve los 5 productos del catálogo', async () => {
    const res = await request(app).get('/api/products');
    expect(res.status).toBe(200);
    expect(res.body).toHaveLength(5);
    expect(res.body[0]).toEqual(
      expect.objectContaining({ id: 1, name: expect.any(String), price: expect.any(Number) }),
    );
  });
});

describe('GET /api/products/:id', () => {
  it('devuelve el producto cuando existe', async () => {
    const res = await request(app).get('/api/products/2');
    expect(res.status).toBe(200);
    expect(res.body.id).toBe(2);
  });

  it.each(['999', 'abc'])('devuelve 404 para el id %s', async (id) => {
    const res = await request(app).get(`/api/products/${id}`);
    expect(res.status).toBe(404);
    expect(res.body).toEqual({ error: 'Producto no encontrado' });
  });
});

describe('GET /metrics', () => {
  it('expone métricas en formato Prometheus con el contador por ruta', async () => {
    await request(app).get('/api/products/1');
    const res = await request(app).get('/metrics');
    expect(res.status).toBe(200);
    expect(res.headers['content-type']).toMatch(/text\/plain/);
    expect(res.text).toContain('process_cpu_user_seconds_total');
    expect(res.text).toMatch(
      /http_requests_total\{method="GET",route="\/api\/products\/:id",status_code="200"\} \d+/,
    );
    expect(res.text).toContain('http_request_duration_seconds_bucket');
  });

  it('agrupa las rutas desconocidas como unmatched', async () => {
    await request(app).get('/no-existe');
    const res = await request(app).get('/metrics');
    expect(res.text).toMatch(/route="unmatched",status_code="404"/);
  });
});
