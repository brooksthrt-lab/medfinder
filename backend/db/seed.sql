INSERT INTO pharmacies (name, phone, address, location, status) VALUES
('Test Pharmacy A', '+251911000001', 'Near Bole Road',
 ST_SetSRID(ST_MakePoint(38.7890, 8.9950), 4326)::geography, 'approved'),
('Test Pharmacy B', '+251911000002', 'Near Meskel Square',
 ST_SetSRID(ST_MakePoint(38.7610, 9.0100), 4326)::geography, 'approved'),
('Test Pharmacy C', '+251911000003', 'Near Piassa',
 ST_SetSRID(ST_MakePoint(38.7520, 9.0350), 4326)::geography, 'approved');

INSERT INTO medicines (name, strength, form, aliases) VALUES
('Amoxicillin', '500mg', 'capsule', ARRAY['Amoxil']),
('Paracetamol', '500mg', 'tablet', ARRAY['Panadol','Acetaminophen']),
('Ibuprofen', '400mg', 'tablet', ARRAY['Brufen']),
('Metformin', '500mg', 'tablet', ARRAY['Glucophage']),
('Omeprazole', '20mg', 'capsule', ARRAY['Losec']);