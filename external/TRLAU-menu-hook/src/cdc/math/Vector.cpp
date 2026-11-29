#include "Vector.h"

#include <math.h>

void cdc::Vector::operator +=(Vector* b)
{
	vec128 = _mm_add_ps(vec128, b->vec128);
}

void cdc::Vector::operator -=(Vector* b)
{
	vec128 = _mm_sub_ps(vec128, b->vec128);
}

void cdc::Vector::operator *=(Vector* b)
{
	vec128 = _mm_mul_ps(vec128, b->vec128);
}

void cdc::Vector::operator /=(Vector* b)
{
	vec128 = _mm_div_ps(vec128, b->vec128);
}

void cdc::Vector::operator *=(float b)
{
	vec128 = _mm_mul_ps(vec128, _mm_shuffle_ps(_mm_set_ss(b), _mm_set_ss(b), _MM_SHUFFLE(0, 0, 0, 0)));
}

void cdc::Vector::operator /=(float b)
{
	vec128 = _mm_div_ps(vec128, _mm_shuffle_ps(_mm_set_ss(b), _mm_set_ss(b), _MM_SHUFFLE(0, 0, 0, 0)));
}

float cdc::Vector::operator -(cdc::Vector* b)
{
	// https://stackoverflow.com/a/2264878/9398242
	auto diff = _mm_sub_ps(vec128, b->vec128);
	auto sqr = _mm_mul_ps(diff, diff);

	float components[4];
	_mm_storeu_ps(components, sqr);
	return sqrtf(components[0] + components[1] + components[2]);
}