/* Анализ данных для агентства недвижимости
 * Решаем ad hoc задачи
 * 
 * Автор: Ананьев Егор
*/

-- Задача 1: Время активности объявлений
-- Определим аномальные значения (выбросы) по значению перцентилей:
WITH limits AS (
    SELECT
        PERCENTILE_CONT(0.99) WITHIN GROUP (ORDER BY total_area) AS total_area_limit,
        PERCENTILE_DISC(0.99) WITHIN GROUP (ORDER BY rooms) AS rooms_limit,
        PERCENTILE_DISC(0.99) WITHIN GROUP (ORDER BY balcony) AS balcony_limit,
        PERCENTILE_CONT(0.99) WITHIN GROUP (ORDER BY ceiling_height) AS ceiling_height_limit_h,
        PERCENTILE_CONT(0.01) WITHIN GROUP (ORDER BY ceiling_height) AS ceiling_height_limit_l
    FROM real_estate.flats
),
-- Найдём id объявлений, которые не содержат выбросы, также оставим пропущенные данные:
filtered_id AS (
    SELECT id
    FROM real_estate.flats
    WHERE
        total_area < (SELECT total_area_limit FROM limits)
        AND (rooms < (SELECT rooms_limit FROM limits) OR rooms IS NULL)
        AND (balcony < (SELECT balcony_limit FROM limits) OR balcony IS NULL)
        AND ((ceiling_height < (SELECT ceiling_height_limit_h FROM limits)
            AND ceiling_height > (SELECT ceiling_height_limit_l FROM limits)) OR ceiling_height IS NULL)
    ),
    -- Категоризируем данные по региону и по количеству дней активности
    category_region_and_days_exposition AS (
    SELECT *, ROUND((a.last_price/f.total_area)::numeric, 2) AS cost_per_meter,
    CASE 
	    WHEN c.city='Санкт-Петербург' THEN 'Санкт-Петербург' 
	    ELSE 'ЛенОбл' 
	    END AS "Регион",
    CASE 
		WHEN a.days_exposition BETWEEN 1 AND 30 THEN '1-30 days'
		WHEN a.days_exposition BETWEEN 31 AND 90 THEN '31-90 days'
		WHEN a.days_exposition BETWEEN 91 AND 180 THEN '91-180 days'
		WHEN a.days_exposition >= 181 THEN '>=181 days'
		ELSE 'non category'
	END AS "Сегмент активности"
    FROM real_estate.flats AS f
    LEFT JOIN real_estate.city AS c USING(city_id)
    LEFT JOIN real_estate.type AS t USING(type_id)
    LEFT JOIN real_estate.advertisement AS a USING(id)
    WHERE t.type='город' AND id IN (SELECT * FROM filtered_id) AND EXTRACT (YEAR FROM a.first_day_exposition) BETWEEN 2015 AND 2018 -- фильтруем объявления только по городам, без аномальных данных и только за период с 2015 по 2018 год
    )
SELECT "Регион", "Сегмент активности",
COUNT(*) AS "Количество объявлений",
ROUND(COUNT(*) * 100.0 / SUM(COUNT(*)) OVER (PARTITION BY "Регион"), 2) AS "Доля объявлений в разрезе региона",
ROUND(AVG(cost_per_meter)::NUMERIC,2) AS "Средняя стоимость квадратного метра",
ROUND(AVG(total_area)::NUMERIC,2) AS "Средняя площадь",
PERCENTILE_DISC (0.5) WITHIN GROUP (ORDER BY rooms) AS "Медиана количества комнат",
PERCENTILE_DISC (0.5) WITHIN GROUP (ORDER BY balcony) AS "Медиана количества балконов",
PERCENTILE_DISC (0.5) WITHIN GROUP (ORDER BY floor) AS "Медиана этажа квартиры"
FROM category_region_and_days_exposition
GROUP BY "Регион", "Сегмент активности"
ORDER BY "Регион" DESC, "Сегмент активности" ASC;


-- Задача 2: Сезонность объявлений
-- Определим аномальные значения (выбросы) по значению перцентилей:
WITH limits AS (
    SELECT
        PERCENTILE_CONT(0.99) WITHIN GROUP (ORDER BY total_area) AS total_area_limit,
        PERCENTILE_DISC(0.99) WITHIN GROUP (ORDER BY rooms) AS rooms_limit,
        PERCENTILE_DISC(0.99) WITHIN GROUP (ORDER BY balcony) AS balcony_limit,
        PERCENTILE_CONT(0.99) WITHIN GROUP (ORDER BY ceiling_height) AS ceiling_height_limit_h,
        PERCENTILE_CONT(0.01) WITHIN GROUP (ORDER BY ceiling_height) AS ceiling_height_limit_l
    FROM real_estate.flats
),
-- Найдём id объявлений, которые не содержат выбросы, также оставим пропущенные данные:
filtered_id AS(
    SELECT id
    FROM real_estate.flats
    WHERE
        total_area < (SELECT total_area_limit FROM limits)
        AND (rooms < (SELECT rooms_limit FROM limits) OR rooms IS NULL)
        AND (balcony < (SELECT balcony_limit FROM limits) OR balcony IS NULL)
        AND ((ceiling_height < (SELECT ceiling_height_limit_h FROM limits)
            AND ceiling_height > (SELECT ceiling_height_limit_l FROM limits)) OR ceiling_height IS NULL)
    ),
    -- Определим месяц публикации объявления и месяц снятия объявления, а также стоимость метра
months_exposition AS(
	SELECT *, ROUND((a.last_price/f.total_area)::numeric, 2) AS cost_per_meter, 
	EXTRACT (MONTH FROM a.first_day_exposition) AS month_publication_exposition, EXTRACT (MONTH FROM (a.first_day_exposition + (a.days_exposition * '1 day'::INTERVAL))::date) AS month_removed_exposition
	FROM real_estate.flats AS f
    LEFT JOIN real_estate.type AS t USING(type_id)
    LEFT JOIN real_estate.advertisement AS a USING(id)
    WHERE t.type='город' AND id IN (SELECT * FROM filtered_id) AND EXTRACT (YEAR FROM a.first_day_exposition) BETWEEN 2015 AND 2018 -- фильтруем объявления только по городам, без аномальных данных и только за период с 2015 по 2018 год
    ),
    -- Считаем статистику для месяца снятия объявления
stat_removed_exposition AS (
	SELECT month_removed_exposition AS "Месяц снятия",
	COUNT(month_removed_exposition) AS "Количество снятий объявлений",
	ROUND(AVG(cost_per_meter)::NUMERIC,2) AS "Средняя стоимость кв.метра по снятиям",
	ROUND(AVG(total_area)::NUMERIC,2) AS "Средняя площадь по снятиям",
	SUM(COUNT(month_removed_exposition)) OVER () AS "Общее количество снятий"
	FROM months_exposition
	WHERE days_exposition IS NOT NULL -- фильтруем активные объявления
	GROUP BY "Месяц снятия"
	),
 	-- Считаем статистику для месяца публикации объявления
stat_publication_exposition AS (
	SELECT month_publication_exposition AS "Месяц",
	COUNT(month_publication_exposition) AS "Количество публикаций объявлений",
	ROUND(AVG(cost_per_meter)::NUMERIC,2) AS "Средняя стоимость кв.метра по публикациям",
	ROUND(AVG(total_area)::NUMERIC,2) AS "Средняя площадь по публикациям",
	SUM(COUNT(month_publication_exposition)) OVER () AS "Общее количество публикаций"
	FROM months_exposition 
	GROUP BY "Месяц"
	)
SELECT pub."Месяц",
	pub."Количество публикаций объявлений",
	ROUND(pub."Количество публикаций объявлений" * 100 / pub."Общее количество публикаций", 2) AS "Доля публикаций",
    pub."Средняя стоимость кв.метра по публикациям",
    pub."Средняя площадь по публикациям",
    rem."Количество снятий объявлений",
    ROUND(rem."Количество снятий объявлений" * 100 / rem."Общее количество снятий", 2) AS "Доля снятий",
    rem."Средняя стоимость кв.метра по снятиям",
    rem."Средняя площадь по снятиям"
FROM stat_publication_exposition AS pub
LEFT JOIN stat_removed_exposition AS rem ON pub."Месяц"=rem."Месяц снятия"
ORDER BY "Месяц";
